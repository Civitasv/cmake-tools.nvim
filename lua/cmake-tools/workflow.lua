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
local unpack = table.unpack or unpack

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
      return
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
        return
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
  local clean = opt.bang
  local fargs = opt.fargs or {}
  if clean then
    return api.clean(function(result)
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
      api.generate({ fargs = fargs }, callback)
    end)
  end

  -- if exists presets, preset include all info that cmake
  -- needed to execute, so we don't use cmake-kits.json and
  -- cmake-variants.[json|yaml] event they exist.
  local presets_exists = config.base_settings.use_preset and Presets.exists(config.cwd)
  if presets_exists then
    local presets = Presets:parse(config.cwd)

    local find_preset = false
    if config.configure_preset then
      local configure_preset =
        presets:get_configure_preset(config.configure_preset, { include_hidden = true })
      if configure_preset then
        find_preset = true
      end
    end

    if (not config.configure_preset) or (find_preset == false) then
      -- try to determine the confiure preset based on the build preset
      if config.build_preset then
        local build_preset = presets:get_build_preset(config.build_preset)
        if build_preset then
          local preset =
            presets:get_configure_preset(build_preset.configurePreset, { include_hidden = true })
          if preset then
            config.configure_preset = preset.name
          end
        end
      end

      if (not config.configure_preset) or (find_preset == false) then
        -- this will also set value for build type from preset.
        -- default to be "Debug"
        return api.select_configure_preset(function(result)
          if not M.continue_in_project(current_context(), project, callback, result) then
            return
          end
          if not result:is_ok() then
            callback(result)
            return
          end
          api.generate(opt, callback)
        end)
      end
      return
    end

    if config.configure_preset and find_preset then
      -- if exsist preset file and set configure preset, then
      -- set build directory to the `binaryDir` option of `configurePresets`
      local preset = presets:get_configure_preset(config.configure_preset)
      if not preset then
        config.configure_preset = nil
        if config.build_preset then
          local build_preset = presets:get_build_preset(config.build_preset)
          if not build_preset then
            config.build_preset = nil
          end
        end
        return
      end

      config:update_build_type()

      local build_directory = preset.binaryDirExpanded
      if build_directory and build_directory ~= "" then
        config:update_build_dir(build_directory)
      end
      config:generate_build_directory()

      local args = {
        "--preset",
        config.configure_preset,
      }
      vim.list_extend(args, config:generate_options())
      vim.list_extend(args, fargs)

      local env = environment.get_build_environment(config)
      local cmd = const.cmake_command
      local configured_project = context:snapshot(true)
      return utils.execute(
        cmd,
        config.env_script,
        env,
        args,
        config.cwd,
        config.executor,
        ---@param result cmake.Result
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
      api.generate(opt, callback)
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
    --[[ return api.select_build_type(function() ]]
    --[[   api.generate(opt, callback) ]]
    --[[ end) ]]
  end

  -- cmake kits, if cmake-kits.json doesn't exist, kit_option will
  -- be {env={}, args={}}, so it's okay.
  local kit_option = kits.build_env_and_args(
    config.kit,
    config.executor.name == "terminal",
    config.cwd,
    const.cmake_kits_path
  )

  config.env_script = kit_option.env_script
  -- vim.print(config.env_script)

  -- macro expansion for build directory
  local build_dir = config:prepare_build_directory(kits_config)
  config:update_build_dir(build_dir, config:no_expand_build_directory_path())
  config:generate_build_directory()

  local args = {
    "-B",
    config:build_directory_path(),
    "-S",
    ".",
  }
  vim.list_extend(args, variants.build_arglist(config.build_type, config.cwd))
  vim.list_extend(args, kit_option.args)
  vim.list_extend(args, config:generate_options())
  vim.list_extend(args, fargs)

  local env = environment.get_build_environment(config)
  local cmd = const.cmake_command
  env = vim.tbl_extend("keep", env, kit_option.env)
  local configured_project = context:snapshot(true)
  return utils.execute(
    cmd,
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
    return api.clean(function(result)
      if not M.continue_in_project(current_context(), project, callback, result) then
        return
      end
      if result:is_ok() then
        api.build({ fargs = fargs }, callback)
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
          api.build(opt, callback)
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
  if presets_exists then
    local presets = Presets:parse(config.cwd)
    if not config.build_preset then
      return api.select_build_preset(function(result)
        if not M.continue_in_project(current_context(), project, callback, result) then
          return
        end
        if not result:is_ok() then
          callback(result)
          return
        end
        api.generate({ bang = false, fargs = {} }, function(generate_result)
          if not M.continue_in_project(current_context(), project, callback, generate_result) then
            return
          end
          if not generate_result:is_ok() then
            callback(generate_result)
            return
          end
          api.build(opt, callback)
        end)
      end)
    end
    if config.build_preset then
      local build_preset = presets:get_build_preset(config.build_preset)
      if build_preset and build_preset:is_valid() then
        config:update_build_target()
        config:update_build_type()
        use_build_preset = true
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
        api.build(opt, callback)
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

  if opt.target ~= nil then
    vim.list_extend(args, { "--target", opt.target })
    vim.list_extend(args, fargs)
  elseif config.build_target ~= nil then
    vim.list_extend(args, { "--target", unpack(config.build_target) })
    vim.list_extend(args, fargs)
  end

  if config.build_type ~= nil then
    vim.list_extend(args, { "--config", config.build_type })
  end

  vim.list_extend(args, config:build_options())

  local env = environment.get_build_environment(config)
  local cmd = const.cmake_command
  cmd, args = utils.apply_wrap_call(opt.wrap_call, cmd, args)
  return utils.execute(cmd, config.env_script, env, args, config.cwd, config.executor, callback)
end

function M.run(context, api, current_context, opt, callback)
  local config = context.config
  callback = ensure_callback(callback)
  if M.check_active_job(config, callback) then
    return
  end
  local project = context:snapshot()
  opt = opt or {}
  opt.fargs = opt.fargs or {}

  if opt.target then
    -- explicit target requested. use that instead of the configured one
    return api.build({ target = opt.target }, function(build_result)
      if not M.continue_in_project(current_context(), project, callback, build_result) then
        return
      end
      if not build_result:is_ok() then
        callback(build_result)
        return
      end
      local model = config:get_code_model_info()[opt.target]
      local result = config:get_launch_target_from_info(model)
      if not result:is_ok() then
        return callback(result)
      end
      local target_path = result.data

      local launch_path = api.get_launch_path(opt.target)
      local env = environment.get_run_environment(config, opt.target)
      local _args = opt.args and opt.args
        or utils.get_nested(config, "target_settings", opt.target, "args")
        or {}
      local cmd = target_path
      cmd, _args = utils.apply_wrap_call(opt.wrap_call, cmd, _args)
      utils.run(cmd, config.env_script, env, _args, launch_path, config.runner, callback)
    end)
  else
    local result = config:get_launch_target()
    local result_code = result.code
    if result_code == Types.NOT_CONFIGURED or result_code == Types.CANNOT_FIND_CODEMODEL_FILE then
      -- Configure it
      return api.generate(
        { bang = false, fargs = utils.deepcopy(opt.fargs) },
        function(generate_result)
          if not M.continue_in_project(current_context(), project, callback, generate_result) then
            return
          end
          if generate_result:is_ok() then
            api.run(opt, callback)
          else
            callback(generate_result)
          end
        end
      )
    elseif
      result_code == Types.NOT_SELECT_LAUNCH_TARGET
      or result_code == Types.NOT_A_LAUNCH_TARGET
      or result_code == Types.NOT_EXECUTABLE
    then
      -- Re Select a target that could launch
      return api.select_launch_target(false, function(launch_result)
        if not M.continue_in_project(current_context(), project, callback, launch_result) then
          return
        end
        if launch_result:is_ok() then
          api.run(opt, callback)
        else
          callback(launch_result)
        end
      end),
        true
    else -- if result_code == Types.SELECTED_LAUNCH_TARGET_NOT_BUILT
      -- Build select launch target every time
      return api.build(
        { target = config.launch_target, fargs = utils.deepcopy(opt.fargs) },
        function(build_result)
          if not M.continue_in_project(current_context(), project, callback, build_result) then
            return
          end
          if not build_result:is_ok() then
            callback(build_result)
            return
          end
          result = config:get_launch_target()
          if not result:is_ok() then
            return callback(result)
          end
          local target_path = result.data

          local launch_path = api.get_launch_path(api.get_launch_target())

          local env = environment.get_run_environment(config, config.launch_target)
          local cmd, args = utils.apply_wrap_call(opt.wrap_call, target_path, api:get_launch_args())
          utils.run(cmd, config.env_script, env, args, launch_path, config.runner, callback)
        end
      )
    end
  end
end

function M.quick_build(context, api, current_context, opt, callback)
  local config = context.config
  callback = ensure_callback(callback)
  local project = context:snapshot()
  -- if no target was supplied, query via ui select
  if opt.fargs[1] == nil then
    if M.check_active_job(config, callback) then
      return
    end

    if not (config:has_build_directory()) then
      -- configure it
      return api.generate({ bang = false, fargs = {} }, function(result)
        if not M.continue_in_project(current_context(), project, callback, result) then
          return
        end
        if result:is_ok() then
          api.quick_build(opt, callback)
        else
          callback(result)
        end
      end)
    end

    local targets_res = config:build_targets()
    if not targets_res:is_ok() then
      return callback(targets_res)
    end
    local targets, display_targets = targets_res.data.targets, targets_res.data.display_targets

    vim.ui.select(
      display_targets,
      { prompt = "Select target to build" },
      vim.schedule_wrap(function(_, idx)
        if not M.continue_in_project(current_context(), project, callback) then
          return
        end
        if idx then
          api.build({ target = targets[idx] }, callback)
        else
          callback(Result:new_error(Types.NOT_SELECT_BUILD_TARGET, "No target selected: cancelled"))
        end
      end)
    )
  else
    api.build({ target = opt.fargs[1] }, callback)
  end
end

function M.quick_run(context, api, current_context, opt, callback)
  local config = context.config
  callback = ensure_callback(callback)
  local project = context:snapshot()
  -- if no target was supplied, query via ui select
  if opt.fargs[1] == nil then
    if M.check_active_job(config, callback) then
      return
    end

    if not (config:has_build_directory()) then
      -- configure it
      return api.generate({ bang = false, fargs = {} }, function(result)
        if not M.continue_in_project(current_context(), project, callback, result) then
          return
        end
        if result:is_ok() then
          api.quick_run(opt, callback)
        else
          callback(result)
        end
      end)
    end

    local targets_res = config:launch_targets()
    if not targets_res:is_ok() then
      return callback(targets_res)
    end
    local targets, display_targets = targets_res.data.targets, targets_res.data.display_targets

    vim.ui.select(
      display_targets,
      { prompt = "Select target to run" },
      vim.schedule_wrap(function(_, idx)
        if not M.continue_in_project(current_context(), project, callback) then
          return
        end
        if not idx then
          callback(
            Result:new_error(Types.NOT_SELECT_LAUNCH_TARGET, "No target selected: cancelled")
          )
          return
        end
        api.run({ target = targets[idx] }, callback)
      end)
    )
  else
    local target = table.remove(opt.fargs, 1)
    api.run({ target = target, args = opt.fargs }, callback)
  end
end

function M.debug(context, api, current_context, opt, callback)
  local config = context.config
  local const = context.settings
  callback = ensure_callback(callback)
  local project = context:snapshot()
  -- nvim-dap may be loaded after cmake-tools, so require it lazily
  local has_nvim_dap, dap = pcall(require, "dap")
  if not has_nvim_dap then
    local message = "nvim-dap is required for debugging, but it could not be loaded"
    log.error(message)
    return callback(Result:new_error(Types.CMAKE_RUN_FAILED, message))
  end

  if M.check_active_job(config, callback) then
    return
  end

  local env =
    environment.get_run_environment_table(config, opt.target and opt.target or config.launch_target)

  -- nvim.dap expects all env vars as string
  for index, value in pairs(env) do
    env[index] = tostring(value)
  end

  if next(env) == nil then -- dap complains on empty list (env = {})
    env = nil
  end

  local can_debug_result = config:validate_for_debugging()
  if can_debug_result.code == Types.CANNOT_DEBUG_LAUNCH_TARGET then
    -- Select build type to debug
    log.info("Reselect build type to ensure it contains debug information!")
    return api.select_build_type(function(result)
      if not M.continue_in_project(current_context(), project, callback, result) then
        return
      end
      if result:is_ok() then
        api.debug(opt, callback)
      else
        callback(result)
      end
    end)
  end

  local initCmds = function()
    local commands = {}
    local sources = { vim.env.HOME .. "/.lldbinit", vim.fn.getcwd() .. "/.lldbinit" }
    for idx, source in ipairs(sources) do
      local file = io.open(source, "r")
      if file then
        local command = "command source " .. source
        table.insert(commands, command)
        file:close()
      end
    end
    return commands
  end

  if opt.target then
    -- explicit target requested. use that instead of the configured one
    return api.build({ target = opt.target }, function(build_result)
      if not M.continue_in_project(current_context(), project, callback, build_result) then
        return
      end
      if not build_result:is_ok() then
        return callback(build_result)
      end
      local model = config:get_code_model_info()[opt.target]
      local result = config:get_launch_target_from_info(model)
      if not result:is_ok() then
        return callback(result)
      end
      local dap_config = {
        name = opt.target,
        program = result.data,
        cwd = api.get_launch_path(opt.target),
        args = opt.args and opt.args
          or utils.get_nested(config, "target_settings", opt.target, "args")
          or {},
        env = env,
        initCommands = initCmds,
      }
      -- close cmake console
      api.close_executor()
      dap.run(vim.tbl_extend("force", dap_config, const.cmake_dap_configuration))
    end)
  else
    local result = config:get_launch_target()
    local result_code = result.code

    if result_code == Types.NOT_CONFIGURED or result_code == Types.CANNOT_FIND_CODEMODEL_FILE then
      -- Configure it
      return api.generate({ bang = false, fargs = utils.deepcopy(opt.fargs) }, function(result)
        if not M.continue_in_project(current_context(), project, callback, result) then
          return
        end
        if result:is_ok() then
          api.debug(opt, callback)
        else
          callback(result)
        end
      end)
    elseif
      result_code == Types.NOT_SELECT_LAUNCH_TARGET
      or result_code == Types.NOT_A_LAUNCH_TARGET
      or result_code == Types.NOT_EXECUTABLE
    then
      -- Re Select a target that could launch
      return api.select_launch_target(false, function(result)
        if not M.continue_in_project(current_context(), project, callback, result) then
          return
        end
        if result:is_ok() then
          api.debug(opt, callback)
        else
          callback(result)
        end
      end),
        true
    else -- if result_code == Types.SELECTED_LAUNCH_TARGET_NOT_BUILT then
      -- Build select launch target every time
      return api.build(
        { target = config.launch_target, fargs = utils.deepcopy(opt.fargs) },
        function(build_result)
          if not M.continue_in_project(current_context(), project, callback, build_result) then
            return
          end
          if not build_result:is_ok() then
            return callback(build_result)
          end
          result = config:get_launch_target()
          if not result:is_ok() then
            return callback(result)
          end
          local target_path = result.data
          local dap_config = {
            name = config.launch_target,
            program = target_path,
            cwd = api.get_launch_path(api.get_launch_target()),
            args = api:get_launch_args(),
            env = env,
            initCommands = initCmds,
          }
          -- close cmake console
          api.close_executor()
          dap.run(vim.tbl_extend("force", dap_config, const.cmake_dap_configuration))
        end
      )
    end
  end
end

function M.quick_debug(context, api, current_context, opt, callback)
  local config = context.config
  callback = ensure_callback(callback)
  local project = context:snapshot()
  opt = opt or {}
  opt.fargs = opt.fargs or {}
  -- if no target was supplied, query via ui select
  if opt.fargs[1] == nil then
    if M.check_active_job(config, callback) then
      return
    end

    if not (config:has_build_directory()) then
      -- configure it
      return api.generate({ bang = false, fargs = {} }, function(result)
        if not M.continue_in_project(current_context(), project, callback, result) then
          return
        end
        if result:is_ok() then
          api.quick_debug(opt, callback)
        else
          callback(result)
        end
      end)
    end

    local targets_res = config:launch_targets()
    if not targets_res:is_ok() then
      return callback(targets_res)
    end
    local targets, display_targets = targets_res.data.targets, targets_res.data.display_targets

    vim.ui.select(
      display_targets,
      { prompt = "Select target to debug" },
      vim.schedule_wrap(function(_, idx)
        if not M.continue_in_project(current_context(), project, callback) then
          return
        end
        if not idx then
          callback(
            Result:new_error(Types.NOT_SELECT_LAUNCH_TARGET, "No target selected: cancelled")
          )
          return
        end
        api.debug({ target = targets[idx] }, callback)
      end)
    )
  else
    local target = table.remove(opt.fargs, 1)
    api.debug({ target = target, args = opt.fargs }, callback)
  end
end

return M
