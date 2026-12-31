-- CMake command orchestration. The public API owns the current ProjectContext;
-- workflows receive it explicitly and do not require cmake-tools.init.
local utils = require("cmake-tools.utils")
local Types = require("cmake-tools.types")
local Result = require("cmake-tools.result")
local log = require("cmake-tools.log")
local environment = require("cmake-tools.environment")
local Presets = require("cmake-tools.presets")
local variants = require("cmake-tools.variants")
local kits = require("cmake-tools.kits")
local Path = require("cmake-tools.fs_path")
local ctest = require("cmake-tools.test.ctest")

local M = {}

---@param callback? cmake.Callback
---@return cmake.Callback
local function ensure_callback(callback)
  return type(callback) == "function" and callback or function() end
end

---@param config Config
---@param callback fun(result: cmake.Result)
---@return boolean
function M.check_active_job(config, callback)
  if utils.has_active_job(config.runner, config.executor) then
    callback(Result:new_error(Types.ANOTHER_JOB_RUNNING, "Another CMake job already running"))
    return true
  end
  return false
end

---@param config Config
---@param callback fun(result: cmake.Result)
---@return cmake.Result?
function M.get_configuration(config, callback)
  local result = utils.get_cmake_configuration(config.cwd)
  if not result:is_ok() then
    callback(result)
    log.error(result.message)
    return nil
  end
  return result
end

-- A workflow may continue after a picker or process has completed. Never
-- start another task using the settings of a newly selected project.
---@param project_context cmake.ProjectContext
---@param snapshot cmake.Snapshot
---@param callback cmake.Callback
---@param result? cmake.Result
function M.continue_in_project(project_context, snapshot, callback, result)
  if project_context:is_current(snapshot) then
    return true
  end
  if result and not result:is_ok() then
    callback(result)
  else
    callback(Result:new_error(Types.CMAKE_RUN_FAILED, "CMake project changed during workflow"))
  end
  return false
end

--- Clean targets; preserve the no-cache successful no-op.
---@param project cmake.ProjectContext
---@param callback? cmake.Callback
function M.clean(project, callback)
  local config = project.config
  local const = project.settings
  callback = ensure_callback(callback)
  if M.check_active_job(config, callback) then
    return
  end

  if M.get_configuration(config, callback) == nil then
    return
  end

  local path = Path:new(config:build_directory_path())
  if not (path / "CMakeCache.txt"):exists() then
    -- no need to clean up as we do not have a cache
    return callback(Result:new(Types.SUCCESS))
  end

  local args = {
    "--build",
    path.filename,
    "--target",
    "clean",
  }

  local env = environment.get_build_environment(config)
  local cmd = const.cmake_command
  return utils.execute(cmd, config.env_script, env, args, config.cwd, config.executor, callback)
end

--- Install targets from the current build directory.
---@param project cmake.ProjectContext
---@param opt? cmake.InstallOpts
---@param callback? cmake.Callback
function M.install(project, opt, callback)
  local config = project.config
  local const = project.settings
  callback = ensure_callback(callback)
  if M.check_active_job(config, callback) then
    return
  end

  if M.get_configuration(config, callback) == nil then
    return
  end

  opt = opt or {}
  local fargs = opt.fargs or {}

  local cmd, args = utils.apply_wrap_call(
    opt.wrap_call,
    const.cmake_command,
    { "--install", config:build_directory_path() }
  )
  vim.list_extend(args, fargs)
  return utils.execute(cmd, config.env_script, {}, args, config.cwd, config.executor, callback)
end

--- Discover and run CTest selections; generation and the current-project guard
--- are supplied by the facade so delayed continuations cannot use a new project.
---@param context cmake.ProjectContext
---@param api cmake.Api
---@param current_context cmake.CurrentContext
---@param opt? cmake.CommandOpts
---@param callback? cmake.Callback
function M.run_test(context, api, current_context, opt, callback)
  local config = context.config
  local const = context.settings
  callback = ensure_callback(callback)
  if M.check_active_job(config, callback) then
    return
  end
  if M.get_configuration(config, callback) == nil then
    return
  end

  opt = opt or {}
  local snapshot = context:snapshot()
  local ct = config:get_codemodel_targets()
  if not (config:has_build_directory()) or not (ct.code == Types.SUCCESS) then
    -- configure it
    return api.generate({ bang = false, fargs = {} }, function(result)
      if not M.continue_in_project(current_context(), snapshot, callback, result) then
        return
      end
      if result:is_ok() then
        if
          config:has_build_directory() and config:get_codemodel_targets().code == Types.SUCCESS
        then
          M.run_test(context, api, current_context, opt, callback)
        else
          callback(Result:new_error(Types.NOT_CONFIGURED, "No CMake codemodel after configure"))
        end
      else
        callback(result)
      end
    end)
  end

  local env = environment.get_build_environment(config)
  local preset_name = nil
  if config.test_preset and Presets.exists(config.cwd) then
    local presets = Presets:parse(config.cwd)
    local test_preset = presets:get_test_preset(config.test_preset)
    if test_preset and test_preset:isValid() then
      preset_name = config.test_preset
    end
  end
  local build_dir = config:build_directory_path()
  local test_project = context:snapshot(true)

  ctest.list_all_tests(build_dir, preset_name, function(all_tests)
    if not M.continue_in_project(current_context(), test_project, callback) then
      return
    end
    if #all_tests == 0 then
      return callback(Result:new_error(Types.CMAKE_RUN_FAILED, "No CTest tests found"))
    end

    local items = {}
    local display = {}

    local Type = {
      ALL = 1,
      LABEL = 2,
      TEST = 3,
    }

    table.insert(items, { type = Type.ALL })
    table.insert(display, "all")

    if config:ctest_show_labels() then
      local labels = ctest.get_all_labels(all_tests)
      for _, entry in ipairs(labels) do
        table.insert(items, { type = Type.LABEL, label = entry.label })
        table.insert(
          display,
          table.concat({ "[label]", entry.label, "(" .. entry.count, "tests)" }, " ")
        )
      end
    end

    for _, test in ipairs(all_tests) do
      table.insert(items, { type = Type.TEST, name = test.name })
      table.insert(display, test.name)
    end

    -- Move last selected test to front of picker list
    if config.selected_test then
      for idx = 1, #display do
        if display[idx] == config.selected_test then
          table.insert(items, 1, table.remove(items, idx))
          table.insert(display, 1, table.remove(display, idx))
          break
        end
      end
    end

    vim.ui.select(display, { prompt = "select test to run" }, function(choice, idx)
      if not M.continue_in_project(current_context(), test_project, callback) then
        return
      end
      if not idx then
        return callback(Result:new_error(Types.NOT_SELECT_TEST, "No test selected: cancelled"))
      end
      config.selected_test = choice
      local selected = items[idx]
      local run_opt = vim.tbl_extend("force", opt, {
        preset = preset_name,
        build_dir = build_dir,
      })

      if selected.type == Type.LABEL then
        run_opt.label = selected.label
      elseif selected.type == Type.TEST then
        run_opt.test_name = selected.name
      end

      ctest.run(const.ctest_command, env, config, run_opt, callback)
    end)
  end, const.ctest_command, config.cwd)
end

---@param context cmake.ProjectContext
---@param api cmake.Api
---@param current_context cmake.CurrentContext
---@param opt? cmake.CommandOpts
---@param callback? cmake.Callback
function M.generate(context, api, current_context, opt, callback)
  local config = context.config
  local const = context.settings
  callback = ensure_callback(callback)
  if M.check_active_job(config, callback) then
    return
  end

  if M.get_configuration(config, callback) == nil then
    return
  end

  local project = context:snapshot()
  opt = opt or {}
  local clean = opt.bang
  local fargs = opt.fargs or {}
  if clean then
    return M.clean(context, function(result)
      if not result:is_ok() then
        callback(result)
        return
      end
      if not M.continue_in_project(current_context(), project, callback, result) then
        return
      end
      -- Clear CMakeCache.txt
      if config:has_build_directory() then
        utils.rmfile(config.build_directory / "CMakeCache.txt")
      end
      M.generate(context, api, current_context, { fargs = fargs }, callback)
    end)
  end

  local function configure(args, env)
    local prepared = config:generate_build_directory()
    if not prepared:is_ok() then
      return callback(prepared)
    end
    vim.list_extend(args, config:generate_options())
    vim.list_extend(args, fargs)
    local configured_project = context:snapshot(true)
    return utils.execute(
      const.cmake_command,
      config.env_script,
      env,
      args,
      config.cwd,
      config.executor,
      function(result)
        if result:is_ok() and current_context():is_current(configured_project) then
          config:update_targets()
          api.configure_compile_commands()
          api.create_regenerate_on_save_autocmd()
        end
        callback(result)
      end
    )
  end

  if config.base_settings.use_preset and Presets.exists(config.cwd) then
    local presets = Presets:parse(config.cwd)
    local preset = presets:get_configure_preset(config.configure_preset, { include_hidden = true })
    if not preset and config.build_preset then
      local build = presets:get_build_preset(config.build_preset)
      preset = build
        and presets:get_configure_preset(build.configurePreset, { include_hidden = true })
    end
    if not preset then
      return api.select_configure_preset(function(result)
        if not M.continue_in_project(current_context(), project, callback, result) then
          return
        end
        if not result:is_ok() then
          return callback(result)
        end
        M.generate(context, api, current_context, opt, callback)
      end)
    end
    if preset.hidden then
      config.configure_preset = nil
      return callback(Result:new_error(Types.NOT_SELECT_PRESET, "Cannot configure a hidden preset"))
    end
    config.configure_preset = preset.name
    config:update_build_type()
    config:use_preset_directory(preset)
    return configure({ "--preset", preset.name }, environment.get_build_environment(config))
  end

  -- if exists cmake-kits.json, kit is used to set
  -- environmental variables and args.
  local kits_config = kits.parse(const.cmake_kits_path, config.cwd)
  if kits_config and not config.kit then
    return api.select_kit(function(result)
      if not M.continue_in_project(current_context(), project, callback, result) then
        return
      end
      if not result:is_ok() then
        callback(result)
        return
      end
      M.generate(context, api, current_context, opt, callback)
    end)
  end

  -- specify build type, if exists cmake-variants.json,
  -- this will get build variant from it. Or this will
  -- get build variant from "Debug, Release, RelWithDebInfo, MinSizeRel"
  if not config.build_type or not config.variant then
    -- Use the default variant
    local defaults, _ = variants.get(const.cmake_variants_message, config.cwd)
    config.build_type = table.concat(defaults.val, " + ")
    config.variant = defaults.kv
  end

  -- cmake kits, if cmake-kits.json doesn't exist, kit_option will
  -- be {env={}, args={}}, so it's okay.
  local kit_option = kits.build_env_and_args(config.kit, false, config.cwd, const.cmake_kits_path)

  config.env_script = kit_option.env_script

  -- macro expansion for build directory
  local build_dir = config:prepare_build_directory(kits_config)
  config:update_build_dir(build_dir, config:no_expand_build_directory_path())
  local args = { "-B", config:build_directory_path(), "-S", "." }
  vim.list_extend(args, variants.build_arglist(config.build_type, config.cwd))
  vim.list_extend(args, kit_option.args)
  local env = vim.tbl_extend("keep", environment.get_build_environment(config), kit_option.env)
  return configure(args, env)
end

-- Keep all native options behind one separator, including options from setup.
local function add_build_options(args, defaults, extra)
  local native = {}
  local separated = false
  for _, options in ipairs({ defaults, extra }) do
    local output = args
    for _, arg in ipairs(options) do
      if arg == "--" and output == args then
        output = native
        separated = true
      else
        table.insert(output, arg)
      end
    end
  end
  if separated then
    table.insert(args, "--")
    vim.list_extend(args, native)
  end
end

---@param config Config
---@param targets string|string[]|nil
---@param preserve_override boolean
---@return string[]?
local function resolve_build_targets(config, targets, preserve_override)
  if targets == nil then
    return nil
  end
  ---@type string[]
  local target_list = type(targets) == "string" and { targets } or targets
  if #target_list == 0 then
    return nil
  end
  if #target_list == 1 and target_list[1] == "all" then
    if not preserve_override then
      return nil
    end
    return { config:default_build_target() }
  end

  local has_all = false
  for _, target in ipairs(target_list) do
    if target == "all" then
      has_all = true
      break
    end
  end
  if not has_all then
    return target_list
  end

  local default_target = config:default_build_target()
  ---@type string[]
  local resolved = {}
  ---@type table<string, boolean>
  local seen = {}
  for _, target in ipairs(target_list) do
    local name = target == "all" and default_target or target
    if not seen[name] then
      seen[name] = true
      table.insert(resolved, name)
    end
  end
  return resolved
end

---@param context cmake.ProjectContext
---@param api cmake.Api
---@param current_context cmake.CurrentContext
---@param opt? cmake.BuildOpts
---@param callback? cmake.Callback
function M.build(context, api, current_context, opt, callback)
  local config = context.config
  local const = context.settings
  callback = ensure_callback(callback)
  if M.check_active_job(config, callback) then
    return
  end

  if M.get_configuration(config, callback) == nil then
    return
  end

  local project = context:snapshot()
  opt = opt or {}
  local clean = opt.bang or false
  local fargs = opt.fargs or {}
  if clean then
    return M.clean(context, function(result)
      if not M.continue_in_project(current_context(), project, callback, result) then
        return
      end
      if result:is_ok() then
        M.build(
          context,
          api,
          current_context,
          vim.tbl_extend("force", opt, { bang = false }),
          callback
        )
      else
        callback(result)
      end
    end)
  end

  local ct = config:get_codemodel_targets()
  if not (config:has_build_directory()) or not (ct.code == Types.SUCCESS) then
    -- configure it
    return api.generate({ bang = false, fargs = {} }, function(result)
      if not M.continue_in_project(current_context(), project, callback, result) then
        return
      end
      if result:is_ok() then
        if
          config:has_build_directory() and config:get_codemodel_targets().code == Types.SUCCESS
        then
          M.build(context, api, current_context, opt, callback)
        else
          callback(Result:new_error(Types.NOT_CONFIGURED, "No CMake codemodel after configure"))
        end
      else
        callback(result)
      end
    end)
  end

  local presets_exists = config.base_settings.use_preset and Presets.exists(config.cwd)
  local use_build_preset = false
  local preset_has_targets = false
  if presets_exists then
    local presets = Presets:parse(config.cwd)
    if not config.build_preset and #presets.buildPresets > 1 then
      local previous = config.configure_preset
      return api.select_build_preset(function(result)
        if not M.continue_in_project(current_context(), project, callback, result) then
          return
        end
        if not result:is_ok() then
          callback(result)
          return
        end
        if config.configure_preset == previous then
          return M.build(context, api, current_context, opt, callback)
        end
        api.generate({ bang = false, fargs = {} }, function(generate_result)
          if not M.continue_in_project(current_context(), project, callback, generate_result) then
            return
          end
          if not generate_result:is_ok() then
            callback(generate_result)
            return
          end
          M.build(context, api, current_context, opt, callback)
        end)
      end)
    end
    if config.build_preset then
      local build_preset = presets:get_build_preset(config.build_preset)
      if build_preset and build_preset:is_valid() then
        config:update_build_target({ preserve_manual = true })
        config:update_build_type()
        use_build_preset = true
        local preset_targets = build_preset:get_build_target()
        preset_has_targets = preset_targets ~= nil and #preset_targets > 0
      end
    end
  end

  -- If presets exists, use build target from it
  if presets_exists == false and opt.target == nil and config.build_target == nil then
    return api.select_build_target(true, function(result)
      if not M.continue_in_project(current_context(), project, callback, result) then
        return
      end
      if result:is_ok() then
        M.build(context, api, current_context, opt, callback)
      else
        callback(result)
      end
    end)
  end

  local args

  if use_build_preset then
    args = { "--build", "--preset", config.build_preset } -- preset don't need define build dir.
  else
    args = {
      "--build",
      config:build_directory_path(),
    }
  end

  local resolved_targets = resolve_build_targets(
    config,
    opt.target or config.build_target,
    use_build_preset and preset_has_targets
  )
  if resolved_targets and #resolved_targets > 0 then
    table.insert(args, "--target")
    vim.list_extend(args, resolved_targets)
  end
  if config.build_type then
    vim.list_extend(args, { "--config", config.build_type })
  end
  add_build_options(args, config:build_options(), fargs)

  local env = environment.get_build_environment(config)
  local cmd = const.cmake_command
  cmd, args = utils.apply_wrap_call(opt.wrap_call, cmd, args)
  return utils.execute(cmd, config.env_script, env, args, config.cwd, config.executor, callback)
end

local function init_commands()
  local commands = {}
  for _, source in ipairs({ vim.env.HOME .. "/.lldbinit", vim.fn.getcwd() .. "/.lldbinit" }) do
    if vim.fn.filereadable(source) == 1 then
      table.insert(commands, "command source " .. source)
    end
  end
  return commands
end

---@param context cmake.ProjectContext
---@param api cmake.Api
---@param current_context cmake.CurrentContext
---@param opt cmake.RunOpts
---@param callback fun(result: cmake.Result)
---@param dap? {run: fun(config: cmake.DapConfig)}
local function launch(context, api, current_context, opt, callback, dap)
  local config = context.config
  if M.check_active_job(config, callback) then
    return
  end
  local project = context:snapshot()
  local function proceed(result)
    if not M.continue_in_project(current_context(), project, callback, result) then
      return false
    end
    if not result:is_ok() then
      callback(result)
      return false
    end
    return true
  end

  local function build(target)
    return api.build({ target = target, fargs = opt.fargs }, function(built)
      if not proceed(built) then
        return
      end
      local model, err = config:get_code_model_info()
      if err then
        return callback(err)
      end
      local result = config:get_launch_target_from_info(model[target])
      if not result:is_ok() then
        return callback(result)
      end
      local program = result.data
      if type(program) ~= "string" then
        return callback(Result:new_error(Types.NOT_EXECUTABLE, "Missing launch path"))
      end
      local cwd = api.get_launch_path(target)
      local args = opt.target and opt.args
        or utils.get_nested(config, "target_settings", target, "args")
        or {}
      local env = environment.get_run_environment(config, target)
      if not dap then
        local cmd, argv = utils.apply_wrap_call(opt.wrap_call, program, args)
        return utils.run(cmd, config.env_script, env, argv, cwd, config.runner, callback)
      end
      for key, value in pairs(env) do
        env[key] = tostring(value)
      end
      local options = vim.tbl_extend("force", {
        name = target,
        program = program,
        cwd = cwd,
        args = args,
        env = next(env) and env or nil,
        initCommands = init_commands,
      }, context.settings.cmake_dap_configuration)
      api.close_executor()
      local ok, message = pcall(dap.run, options)
      if not ok then
        return callback(Result:new_error(Types.CMAKE_RUN_FAILED, tostring(message)))
      end
      callback(Result:new(Types.SUCCESS))
    end)
  end

  local function select_target(configured)
    if opt.target then
      return build(opt.target)
    end
    local result = config:get_launch_target()
    local code = result.code
    if code == Types.NOT_CONFIGURED or code == Types.CANNOT_FIND_CODEMODEL_FILE then
      if configured then
        return callback(
          Result:new_error(Types.NOT_CONFIGURED, "No CMake codemodel after configure")
        )
      end
      return api.generate({ fargs = opt.fargs or {} }, function(generated)
        if proceed(generated) then
          select_target(true)
        end
      end)
    end
    if
      code == Types.NOT_SELECT_LAUNCH_TARGET
      or code == Types.NOT_A_LAUNCH_TARGET
      or code == Types.NOT_EXECUTABLE
    then
      return api.select_launch_target(false, function(selected)
        if proceed(selected) then
          build(config.launch_target)
        end
      end),
        true
    end
    if not result:is_ok() and code ~= Types.SELECTED_LAUNCH_TARGET_NOT_BUILT then
      return callback(result)
    end
    return build(config.launch_target)
  end

  if dap and not config:validate_for_debugging():is_ok() then
    log.info("Reselect build type to ensure it contains debug information!")
    return api.select_build_type(function(selected)
      if not proceed(selected) then
        return
      end
      local checked = config:validate_for_debugging()
      if not checked:is_ok() then
        return callback(checked)
      end
      select_target(false)
    end)
  end
  return select_target(false)
end

---@param context cmake.ProjectContext
---@param api cmake.Api
---@param current_context cmake.CurrentContext
---@param opt? cmake.RunOpts
---@param callback? cmake.Callback
function M.run(context, api, current_context, opt, callback)
  return launch(context, api, current_context, opt or {}, ensure_callback(callback))
end

---@param context cmake.ProjectContext
---@param api cmake.Api
---@param current_context cmake.CurrentContext
---@param opt? cmake.RunOpts
---@param callback? cmake.Callback
function M.debug(context, api, current_context, opt, callback)
  callback = ensure_callback(callback)
  local ok, dap = pcall(require, "dap")
  if not ok then
    local message = "nvim-dap is required for debugging, but it could not be loaded"
    log.error(message)
    return callback(Result:new_error(Types.CMAKE_RUN_FAILED, message))
  end
  return launch(context, api, current_context, opt or {}, callback, dap)
end

---@param context cmake.ProjectContext
---@param api cmake.Api
---@param current_context cmake.CurrentContext
---@param opt? cmake.CommandOpts
---@param callback? cmake.Callback
---@param action "build"|"run"|"debug"
local function quick(context, api, current_context, opt, callback, action)
  callback = ensure_callback(callback)
  local config = context.config
  local project = context:snapshot()
  local fargs = opt and opt.fargs or {}
  local function dispatch(target, args)
    if action == "build" then
      return api.build({ target = target, fargs = args }, callback)
    end
    return api[action]({ target = target, args = args }, callback)
  end
  if fargs[1] then
    return dispatch(fargs[1], vim.list_slice(fargs, 2))
  end
  if M.check_active_job(config, callback) then
    return
  end
  local function pick()
    local building = action == "build"
    local result = building and config:build_targets() or config:launch_targets()
    if not result:is_ok() then
      return callback(result)
    end
    if #result.data.targets == 0 then
      local code = building and Types.NOT_SELECT_BUILD_TARGET or Types.NOT_SELECT_LAUNCH_TARGET
      return callback(Result:new_error(code, "No matching targets"))
    end
    vim.ui.select(
      result.data.display_targets,
      { prompt = "Select target to " .. action },
      vim.schedule_wrap(function(_, idx)
        if not M.continue_in_project(current_context(), project, callback) then
          return
        end
        if not idx then
          local code = building and Types.NOT_SELECT_BUILD_TARGET or Types.NOT_SELECT_LAUNCH_TARGET
          return callback(Result:new_error(code, "No target selected: cancelled"))
        end
        dispatch(result.data.targets[idx])
      end)
    )
  end
  if config:has_build_directory() then
    return pick()
  end
  return api.generate({ fargs = {} }, function(result)
    if not M.continue_in_project(current_context(), project, callback, result) then
      return
    end
    if not result:is_ok() then
      return callback(result)
    end
    pick()
  end)
end

---@param context cmake.ProjectContext
---@param api cmake.Api
---@param current_context cmake.CurrentContext
---@param opt? cmake.CommandOpts
---@param callback? cmake.Callback
function M.quick_build(context, api, current_context, opt, callback)
  return quick(context, api, current_context, opt, callback, "build")
end

---@param context cmake.ProjectContext
---@param api cmake.Api
---@param current_context cmake.CurrentContext
---@param opt? cmake.CommandOpts
---@param callback? cmake.Callback
function M.quick_run(context, api, current_context, opt, callback)
  return quick(context, api, current_context, opt, callback, "run")
end

---@param context cmake.ProjectContext
---@param api cmake.Api
---@param current_context cmake.CurrentContext
---@param opt? cmake.CommandOpts
---@param callback? cmake.Callback
function M.quick_debug(context, api, current_context, opt, callback)
  return quick(context, api, current_context, opt, callback, "debug")
end

return M
