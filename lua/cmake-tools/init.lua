-- cmake-tools's API
local utils = require("cmake-tools.utils")
local Types = require("cmake-tools.types")
local const = require("cmake-tools.const")
local Project = require("cmake-tools.project")
local variants = require("cmake-tools.variants")
local kits = require("cmake-tools.kits")
local Presets = require("cmake-tools.presets")
local log = require("cmake-tools.log")
local hints = require("cmake-tools.hints")
local window = require("cmake-tools.window")
local environment = require("cmake-tools.environment")
local file_picker = require("cmake-tools.file_picker")
local scratch = require("cmake-tools.scratch")
local Result = require("cmake-tools.result")
local Path = require("plenary.path")

local ctest = require("cmake-tools.test.ctest")

-- Keep the Config reference for the existing public API during migration.
local config
local project_context

local cmake = {}

---@class cmake.CommandOpts : vim.api.keyset.create_user_command.command_args
---@field target? string
---@field args? string[]

--- Setup cmake-tools
---@param values table
function cmake.setup(values)
  const.setup(values)
  Project.setup(const)

  require("cmake-tools.notification").setup(const.cmake_notifications)

  project_context = Project.new(const)
  config = project_context.config

  local is_executor_installed = utils.get_executor(config.executor.name).is_installed()
  local is_runner_installed = utils.get_runner(config.runner.name).is_installed()
  if type(is_executor_installed) == "string" then
    log.error(is_executor_installed)
  end
  if type(is_runner_installed) == "string" then
    log.error(is_runner_installed)
  end

  cmake.register_telescope_function()
  cmake.register_dap_function()
  cmake.register_autocmd()
  cmake.register_autocmd_provided_by_users()
  cmake.register_scratch_buffer(config.executor.name, config.runner.name)
end

---@param callback fun(result: cmake.Result)
---@return boolean
local function check_active_job_and_notify(callback)
  if utils.has_active_job(config.runner, config.executor) then
    callback(Result:new_error(Types.ANOTHER_JOB_RUNNING, "Another CMake job already running"))
    return true
  end
  return false
end

---@param callback fun(result: cmake.Result)
---@return cmake.Result?
local function get_cmake_configuration_or_notify(callback)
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
local function continue_in_project(snapshot, callback, result)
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

--- Generate build system for this project, much like the `cmake command`
---@param opt cmake.CommandOpts
---@param callback? fun(result: cmake.Result)
function cmake.generate(opt, callback)
  callback = callback or function() end
  if check_active_job_and_notify(callback) then
    return
  end

  if get_cmake_configuration_or_notify(callback) == nil then
    return
  end

  local project = project_context:snapshot()
  local clean = opt.bang
  local fargs = opt.fargs or {}
  if clean then
    return cmake.clean(function(result)
      if not result:is_ok() then
        callback(result)
        return
      end
      if not continue_in_project(project, callback, result) then
        return
      end
      -- Clear CMakeCache.txt
      if config:has_build_directory() then
        utils.rmfile(config.build_directory / "CMakeCache.txt")
      end
      cmake.generate({ fargs = fargs }, callback)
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
        return cmake.select_configure_preset(function(result)
          if not continue_in_project(project, callback, result) then
            return
          end
          if not result:is_ok() then
            callback(result)
            return
          end
          cmake.generate(opt, callback)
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
      local configured_project = project_context:snapshot(true)
      return utils.execute(
        cmd,
        config.env_script,
        env,
        args,
        config.cwd,
        config.executor,
        ---@param result cmake.Result
        function(result)
          if result:is_ok() and project_context:is_current(configured_project) then
            config:update_targets()
            cmake.configure_compile_commands()
            cmake.create_regenerate_on_save_autocmd()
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
    return cmake.select_kit(function(result)
      if not continue_in_project(project, callback, result) then
        return
      end
      if not result:is_ok() then
        callback(result)
        return
      end
      cmake.generate(opt, callback)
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
    --[[ return cmake.select_build_type(function() ]]
    --[[   cmake.generate(opt, callback) ]]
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
  local configured_project = project_context:snapshot(true)
  return utils.execute(
    cmd,
    config.env_script,
    env,
    args,
    config.cwd,
    config.executor,
    function(result)
      if result:is_ok() and project_context:is_current(configured_project) then
        config:update_targets()
        cmake.configure_compile_commands()
        cmake.create_regenerate_on_save_autocmd()
      end
      callback(result)
    end
  )
end

--- Clean targets
---@param callback? fun(result: cmake.Result)
function cmake.clean(callback)
  callback = callback or function() end
  if check_active_job_and_notify(callback) then
    return
  end

  if get_cmake_configuration_or_notify(callback) == nil then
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

---@class cmake.BuildOpts:cmake.CommandOpts
---@field wrap_call string[]?

--- Build this project using the make toolchain of target platform
--- think it as `cmake --build .`
---@param opt? cmake.BuildOpts
---@param callback? fun(result: cmake.Result)
function cmake.build(opt, callback)
  callback = callback or function() end
  if check_active_job_and_notify(callback) then
    return
  end

  if get_cmake_configuration_or_notify(callback) == nil then
    return
  end

  local project = project_context:snapshot()
  opt = opt or {}
  local clean = opt.bang or false
  local fargs = opt.fargs or {}
  if clean then
    return cmake.clean(function(result)
      if not continue_in_project(project, callback, result) then
        return
      end
      if result:is_ok() then
        cmake.build({ fargs = fargs }, callback)
      else
        callback(result)
      end
    end)
  end

  local ct = config:get_codemodel_targets()
  if not (config:has_build_directory()) or not (ct.code == Types.SUCCESS) then
    -- configure it
    return cmake.generate({ bang = false, fargs = {} }, function(result)
      if not continue_in_project(project, callback, result) then
        return
      end
      if result:is_ok() then
        if
          config:has_build_directory() and config:get_codemodel_targets().code == Types.SUCCESS
        then
          cmake.build(opt, callback)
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
      return cmake.select_build_preset(function(result)
        if not continue_in_project(project, callback, result) then
          return
        end
        if not result:is_ok() then
          callback(result)
          return
        end
        cmake.generate({ bang = false, fargs = {} }, function(generate_result)
          if not continue_in_project(project, callback, generate_result) then
            return
          end
          if not generate_result:is_ok() then
            callback(generate_result)
            return
          end
          cmake.build(opt, callback)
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
    return cmake.select_build_target(true, function(result)
      if not continue_in_project(project, callback, result) then
        return
      end
      if result:is_ok() then
        cmake.build(opt, callback)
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

---@param opt vim.api.keyset.create_user_command.command_args
---@param callback? fun(result: cmake.Result)
function cmake.quick_build(opt, callback)
  callback = callback or function() end
  local project = project_context:snapshot()
  -- if no target was supplied, query via ui select
  if opt.fargs[1] == nil then
    if check_active_job_and_notify(callback) then
      return
    end

    if not (config:has_build_directory()) then
      -- configure it
      return cmake.generate({ bang = false, fargs = {} }, function(result)
        if not continue_in_project(project, callback, result) then
          return
        end
        if result:is_ok() then
          cmake.quick_build(opt, callback)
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
        if not continue_in_project(project, callback) then
          return
        end
        if idx then
          cmake.build({ target = targets[idx] }, callback)
        else
          callback(Result:new_error(Types.NOT_SELECT_BUILD_TARGET, "No target selected: cancelled"))
        end
      end)
    )
  else
    cmake.build({ target = opt.fargs[1] }, callback)
  end
end

function cmake.stop_executor()
  utils.stop_executor(config.executor)
end

function cmake.stop_runner()
  utils.stop_runner(config.runner)
end

---@class cmake.InstallOpts: cmake.CommandOpts
---@field wrap_call string[]?

--- CMake install targets
---@param opt? cmake.InstallOpts
---@param callback? fun(result: cmake.Result)
function cmake.install(opt, callback)
  callback = callback or function() end
  if check_active_job_and_notify(callback) then
    return
  end

  if get_cmake_configuration_or_notify(callback) == nil then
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

function cmake.close_executor()
  utils.close_executor(config.executor)
end

function cmake.close_runner()
  utils.close_runner(config.runner)
end

function cmake.open_executor()
  utils.show_executor(config.executor)
end

function cmake.open_runner()
  utils.show_runner(config.runner)
end

function cmake.open_cache()
  local path = cmake.get_build_directory() .. "/CMakeCache.txt"
  local file = io.open(path, "r")
  if file then
    file:close()
    vim.cmd("edit " .. path)
  else
    vim.notify("CMakeCache.txt not found", vim.log.levels.ERROR)
  end
end

---@param path string
---@param vars table<string, string|number|table>
---@return string
function cmake.substitute_path(path, vars)
  for key, value in pairs(vars) do
    if type(value) == "string" or type(value) == "number" then
      path = path:gsub("${" .. key .. "}", value)
    else
      if next(value) then
        local prefix = key .. "."
        for innerkey, innervalue in pairs(value) do
          if type(innervalue) == "string" or type(innervalue) == "number" then
            path = path:gsub("${" .. prefix .. innerkey .. "}", innervalue)
          end
        end
      end
    end
  end

  return path
end

---@param target string
---@return string
function cmake.get_launch_path(target)
  local model = config:get_code_model_info()[target]
  local result = config:get_launch_target_from_info(model)
  local target_path = result.data

  local launch_path = vim.fn.fnamemodify(target_path, ":h")

  if config.base_settings.working_dir and type(config.base_settings.working_dir) == "string" then
    launch_path =
      cmake.substitute_path(config.base_settings.working_dir, cmake.get_target_vars(target))
  end

  if
    config.target_settings[target]
    and config.target_settings[target].working_dir
    and type(config.target_settings[target].working_dir) == "string"
  then
    launch_path = config.target_settings[target].working_dir
    launch_path = cmake.substitute_path(launch_path, cmake.get_target_vars(target))
  end

  return launch_path
end

---@class cmake.RunOpts:cmake.CommandOpts
---@field wrap_call string[]?

-- Run executable targets
---@param opt? cmake.RunOpts
---@param callback? fun(result: cmake.Result)
function cmake.run(opt, callback)
  callback = callback or function() end
  if check_active_job_and_notify(callback) then
    return
  end
  local project = project_context:snapshot()
  opt = opt or {}
  opt.fargs = opt.fargs or {}

  if opt.target then
    -- explicit target requested. use that instead of the configured one
    return cmake.build({ target = opt.target }, function(build_result)
      if not continue_in_project(project, callback, build_result) then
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

      local launch_path = cmake.get_launch_path(opt.target)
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
      return cmake.generate(
        { bang = false, fargs = utils.deepcopy(opt.fargs) },
        function(generate_result)
          if not continue_in_project(project, callback, generate_result) then
            return
          end
          if generate_result:is_ok() then
            cmake.run(opt, callback)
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
      return cmake.select_launch_target(false, function(launch_result)
        if not continue_in_project(project, callback, launch_result) then
          return
        end
        if launch_result:is_ok() then
          cmake.run(opt, callback)
        else
          callback(launch_result)
        end
      end),
        true
    else -- if result_code == Types.SELECTED_LAUNCH_TARGET_NOT_BUILT
      -- Build select launch target every time
      return cmake.build(
        { target = config.launch_target, fargs = utils.deepcopy(opt.fargs) },
        function(build_result)
          if not continue_in_project(project, callback, build_result) then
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

          local launch_path = cmake.get_launch_path(cmake.get_launch_target())

          local env = environment.get_run_environment(config, config.launch_target)
          local cmd, args =
            utils.apply_wrap_call(opt.wrap_call, target_path, cmake:get_launch_args())
          utils.run(cmd, config.env_script, env, args, launch_path, config.runner, callback)
        end
      )
    end
  end
end

---@param opt vim.api.keyset.create_user_command.command_args
---@param callback? fun(result: cmake.Result)
function cmake.quick_run(opt, callback)
  callback = callback or function() end
  local project = project_context:snapshot()
  -- if no target was supplied, query via ui select
  if opt.fargs[1] == nil then
    if check_active_job_and_notify(callback) then
      return
    end

    if not (config:has_build_directory()) then
      -- configure it
      return cmake.generate({ bang = false, fargs = {} }, function(result)
        if not continue_in_project(project, callback, result) then
          return
        end
        if result:is_ok() then
          cmake.quick_run(opt, callback)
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
        if not continue_in_project(project, callback) then
          return
        end
        if not idx then
          callback(
            Result:new_error(Types.NOT_SELECT_LAUNCH_TARGET, "No target selected: cancelled")
          )
          return
        end
        cmake.run({ target = targets[idx] }, callback)
      end)
    )
  else
    local target = table.remove(opt.fargs, 1)
    cmake.run({ target = target, args = opt.fargs }, callback)
  end
end

-- Set args for launch target
---@param opt vim.api.keyset.create_user_command.command_args
function cmake.launch_args(opt)
  if utils.has_active_job(config.runner, config.executor) then
    return
  end

  if cmake.get_launch_target() ~= nil then
    if not config.target_settings[cmake.get_launch_target()] then
      config.target_settings[cmake.get_launch_target()] = {}
    end

    config.target_settings[cmake.get_launch_target()].args = utils.deepcopy(opt.fargs)
  end
end

---@param callback? fun(result: cmake.Result)
function cmake.select_build_type(callback)
  callback = type(callback) == "function" and callback
    or function(result)
      if result:is_ok() then
        cmake.generate({ bang = false, fargs = {} }, nil)
      end
    end
  if check_active_job_and_notify(callback) then
    return
  end

  if get_cmake_configuration_or_notify(callback) == nil then
    return
  end

  local _, types = variants.get(const.cmake_variants_message, config.cwd)
  -- Put selected build type first
  for idx, type in ipairs(types) do
    if type == config.build_type then
      table.insert(types, 1, table.remove(types, idx))
      break
    end
  end

  local project = project_context:snapshot()
  vim.ui.select(
    types,
    {
      prompt = "Select build type",
      format_item = function(item)
        return item.short .. item.long
      end,
    },
    vim.schedule_wrap(function(build_type)
      if not continue_in_project(project, callback) then
        return
      end
      if not build_type then
        callback(Result:new_error(Types.NOT_SELECT_BUILD_TYPE, "No build type selected: cancelled"))
        return
      end
      config.build_type = build_type.short
      config.variant = build_type.kv
      callback(Result:new(Types.SUCCESS, nil, nil))
    end)
  )
end

---@param callback? fun(result: cmake.Result)
function cmake.select_kit(callback)
  callback = type(callback) == "function" and callback
    or function(result)
      if result:is_ok() then
        cmake.generate({ bang = false, fargs = {} }, nil)
      end
    end
  if check_active_job_and_notify(callback) then
    return
  end

  if get_cmake_configuration_or_notify(callback) == nil then
    return
  end

  local cmake_kits = kits.get(const.cmake_kits_path, config.cwd)
  if cmake_kits then
    -- Put selected kit first
    for idx, kit in ipairs(cmake_kits) do
      if kit == config.kit then
        table.insert(cmake_kits, 1, table.remove(cmake_kits, idx))
        break
      end
    end

    local project = project_context:snapshot()
    vim.ui.select(
      cmake_kits,
      { prompt = "Select cmake kits" },
      vim.schedule_wrap(function(kit)
        if not continue_in_project(project, callback) then
          return
        end
        if not kit then
          callback(Result:new_error(Types.NOT_SELECT_KIT, "No kit selected: cancelled"))
          return
        end
        if config.kit ~= kit then
          config.kit = kit
        end
        callback(Result:new(Types.SUCCESS, nil, nil))
      end)
    )
  else
    callback(Result:new_error(Types.CANNOT_FIND_CMAKE_KITS, "Cannot find CMakeKits file"))
    log.error("Cannot find CMakeKits.[json|yaml] at Root (" .. config.cwd .. ")!!")
  end
end

---@param callback? fun(result: cmake.Result)
function cmake.select_configure_preset(callback)
  callback = type(callback) == "function" and callback
    or function(result)
      if result:is_ok() then
        cmake.generate({ bang = false, fargs = {} }, nil)
      end
    end
  if check_active_job_and_notify(callback) then
    return
  end

  if get_cmake_configuration_or_notify(callback) == nil then
    return
  end

  -- if exists presets
  if Presets.exists(config.cwd) then
    local presets = Presets:parse(config.cwd)
    local configure_preset_names = presets:get_configure_preset_names()
    local format_preset_name = function(p_name)
      local p = presets:get_configure_preset(p_name)
      return p.displayName or p.name
    end
    local project = project_context:snapshot()
    vim.ui.select(
      configure_preset_names,
      {
        prompt = "Select cmake configure presets",
        format_item = format_preset_name,
      },
      vim.schedule_wrap(function(choice)
        if not continue_in_project(project, callback) then
          return
        end
        if not choice then
          callback(Result:new_error(Types.NOT_SELECT_PRESET, "No configure preset selected"))
          return
        end
        if config.configure_preset ~= choice then
          config.configure_preset = choice
          config.build_type = presets:get_configure_preset(choice):get_build_type()
        end
        callback(Result:new(Types.SUCCESS, nil, nil))
      end)
    )
  else
    callback(
      Result:new_error(Types.CANNOT_FIND_PRESETS_FILE, "Cannot find CMake[User]Presets file")
    )
    log.error("Cannot find CMake[User]Presets.json at Root (" .. config.cwd .. ") !!")
  end
end

---@param callback? fun(result: cmake.Result)
function cmake.select_test_preset(callback)
  callback = type(callback) == "function" and callback
    or function(result)
      if result:is_ok() then
        cmake.generate({ bang = false, fargs = {} }, nil)
      end
    end
  if check_active_job_and_notify(callback) then
    return
  end

  if get_cmake_configuration_or_notify(callback) == nil then
    return
  end

  -- if exists presets
  if Presets.exists(config.cwd) then
    local presets = Presets:parse(config.cwd)
    local test_preset_names = presets:get_test_preset_names()
    local format_preset_name = function(p_name)
      local p = presets:get_test_preset(p_name)
      return p.displayName or p.name
    end
    local project = project_context:snapshot()
    vim.ui.select(
      test_preset_names,
      {
        prompt = "Select cmake test preset",
        format_item = format_preset_name,
      },
      vim.schedule_wrap(function(choice)
        if not continue_in_project(project, callback) then
          return
        end
        if not choice then
          callback(Result:new_error(Types.NOT_SELECT_PRESET, "No test preset selected"))
          return
        end
        if config.test_preset ~= choice then
          config.test_preset = choice
        end
        callback(Result:new(Types.SUCCESS, nil, nil))
      end)
    )
  else
    callback(
      Result:new_error(Types.CANNOT_FIND_PRESETS_FILE, "Cannot find CMake[User]Presets file")
    )
    log.error("Cannot find CMake[User]Presets.json at Root (" .. config.cwd .. ") !!")
  end
end

---@param callback? fun(result: cmake.Result)
function cmake.select_build_preset(callback)
  callback = type(callback) == "function" and callback
    or function(result)
      if result:is_ok() then
        cmake.generate({ bang = false, fargs = {} }, nil)
      end
    end
  if check_active_job_and_notify(callback) then
    return
  end

  if get_cmake_configuration_or_notify(callback) == nil then
    return
  end

  -- if exists presets
  if Presets.exists(config.cwd) then
    local presets = Presets:parse(config.cwd)
    local build_preset_names =
      presets:get_build_preset_names({ include_disabled = config:show_disabled_build_presets() })
    local format_preset_name = function(p_name)
      local p = presets:get_build_preset(p_name)
      return p.displayName or p.name
    end
    local project = project_context:snapshot()
    vim.ui.select(
      build_preset_names,
      { prompt = "Select cmake build presets", format_item = format_preset_name },
      vim.schedule_wrap(function(choice)
        if not continue_in_project(project, callback) then
          return
        end
        if not choice then
          callback(Result:new_error(Types.NOT_SELECT_PRESET, "No build preset selected"))
          return
        end

        if config.build_preset ~= choice then
          config.build_preset = choice

          local build_preset = presets:get_build_preset(choice)

          if build_preset and build_preset:is_valid() then
            config:update_build_target()

            local associated_configure_preset =
              presets:get_configure_preset(build_preset.configurePreset, { include_hidden = true })
            local associated_configure_preset_name = associated_configure_preset
                and associated_configure_preset.name
              or nil

            if
              associated_configure_preset_name
              and config.configure_preset ~= associated_configure_preset_name
            then
              config.configure_preset = associated_configure_preset_name
            end
          end
        end

        callback(Result:new(Types.SUCCESS, nil, nil))
      end)
    )
  else
    callback(
      Result:new_error(Types.CANNOT_FIND_PRESETS_FILE, "Cannot find CMake[User]Presets file")
    )
    log.error("Cannot find CMake[User]Presets.json at Root (" .. config.cwd .. ")!!")
  end
end

---@param regenerate boolean
---@param callback? fun(result: cmake.Result)
function cmake.select_build_target(regenerate, callback)
  callback = type(callback) == "function" and callback or function(_) end
  if not (config:has_build_directory()) then
    -- configure it
    return cmake.generate({ bang = false, fargs = {} }, function(result)
      if result:is_ok() then
        cmake.select_build_target(true, callback)
      else
        callback(result)
      end
    end)
  end

  local targets_res = config:build_targets()

  if targets_res.code ~= Types.SUCCESS then
    -- try again
    if not regenerate then
      callback(targets_res)
      return
    else
      return cmake.generate({ bang = true, fargs = {} }, function(result)
        if result:is_ok() then
          cmake.select_build_target(false, callback)
        else
          callback(result)
        end
      end)
    end
  end
  local targets, display_targets = targets_res.data.targets, targets_res.data.display_targets
  local project = project_context:snapshot()
  vim.ui.select(
    display_targets,
    { prompt = "Select build target" },
    vim.schedule_wrap(function(_, idx)
      if not continue_in_project(project, callback) then
        return
      end
      if not idx then
        callback(Result:new_error(Types.NOT_SELECT_BUILD_TARGET, "No target selected: cancelled"))
        return
      end
      config.build_target = { targets[idx] }
      callback(Result:new(Types.SUCCESS, config.build_target, nil))
    end)
  )
end

---@param callback? fun(result: cmake.Result)
function cmake.get_cmake_launch_targets(callback)
  callback = callback or function() end
  if not (config:has_build_directory()) then
    -- configure it
    return cmake.generate({ bang = false, fargs = {} }, function(result)
      if result:is_ok() then
        cmake.get_cmake_launch_targets(callback)
      else
        callback(result)
      end
    end)
  end

  callback(config:launch_targets())
end

---@param regenerate boolean
---@param callback? fun(result: cmake.Result)
function cmake.select_launch_target(regenerate, callback)
  callback = callback or function() end
  if not (config:has_build_directory()) then
    -- configure it
    return cmake.generate({ bang = false, fargs = {} }, function(result)
      if result:is_ok() then
        cmake.select_launch_target(true, callback)
      else
        callback(result)
      end
    end)
  end

  local targets_res = config:launch_targets()

  if targets_res.code ~= Types.SUCCESS then
    -- try again
    if not regenerate then
      return
    else
      return cmake.generate({ bang = true, fargs = {} }, function(result)
        if result:is_ok() then
          cmake.select_launch_target(false, callback)
        else
          callback(result)
        end
      end)
    end
  end
  local targets, display_targets = targets_res.data.targets, targets_res.data.display_targets

  local project = project_context:snapshot()
  vim.ui.select(
    display_targets,
    { prompt = "Select launch target" },
    vim.schedule_wrap(function(_, idx)
      if not continue_in_project(project, callback) then
        return
      end
      if not idx then
        return
      end
      config.launch_target = targets[idx]
      callback(Result:new(Types.SUCCESS, config.launch_target, nil))
    end)
  )
end

---@return cmake.BaseVars
function cmake.get_base_vars()
  ---@class cmake.BaseVars
  local vars = { dir = {} }

  vars.dir.build = config:build_directory_path() .. "/"
  vars.dir.binary = "${dir.binary}"
  return vars
end

---@param str string
---@return boolean ok
---@return table? value
local function convert_to_table(str)
  -- do a roundtrip. this should remove unsupported stuff like function() which vim.inspect cannot convert
  local fn = loadstring(str)
  if not fn then
    return false
  end

  if pcall(function()
    vim.inspect(fn())
  end) then
    str = "return " .. vim.inspect(fn())
    fn = loadstring(str)
    if not fn then
      return false
    end

    return true, fn()
  else
    return false
  end
end

---@param target string
---@return cmake.BaseVars?
function cmake.get_target_vars(target)
  local vars = cmake.get_base_vars()

  config:update_build_directory()

  local codemodel = config:get_code_model_info()
  if not codemodel then
    return
  end
  local model = codemodel[target]
  if not model then
    return
  end
  local result = config:get_launch_target_from_info(model)
  if result.code ~= Types.SUCCESS then
    return
  end
  vars.dir.binary = utils.get_path(result.data)
  return vars
end

function cmake.settings()
  if utils.has_active_job(config.runner, config.executor) then
    return
  end

  local result = utils.get_cmake_configuration(config.cwd)
  if result.code ~= Types.SUCCESS then
    return log.error(result.message)
  end

  if not window.is_open() then
    local prev_build_dir = config.base_settings.build_dir
    local content = "local vars = " .. vim.inspect(cmake.get_base_vars())
    content = content .. "\nreturn " .. vim.inspect(config.base_settings)

    window.set_content(content)
    window.title = "CMake-Tools base settings"
    window.on_save = function(str)
      local ok, val = convert_to_table(str)
      if ok then
        config.base_settings = val
      end
    end

    window.on_exit = function(str)
      local ok, val = convert_to_table(str)
      if ok then
        config.base_settings = val
        if prev_build_dir ~= config.base_settings.build_dir then
          cmake.select_build_dir({ args = config.base_settings.build_dir })
        end
      end
    end
    window.open()
  end
end

---@param opt vim.api.keyset.create_user_command.command_args
function cmake.target_settings(opt)
  if utils.has_active_job(config.runner, config.executor) then
    return
  end

  local result = utils.get_cmake_configuration(config.cwd)
  if result.code ~= Types.SUCCESS then
    return log.error(result.message)
  end

  local target = opt.fargs[1] or cmake.get_launch_target()

  if target == nil then
    log.warn("No launch target selected!")
    return
  end

  if not window.is_open() then
    if not config.target_settings[target] then
      config.target_settings[target] = {}
    end

    -- insert missing fields
    config.target_settings[target] = vim.tbl_deep_extend("keep", config.target_settings[target], {
      args = {},
      inherit_base_environment = true,
      env = {},
    })
    local target_vars = cmake.get_target_vars(target)
    if not target_vars then
      log.info("Target has not been configured!")
      return
    end

    local content = "local vars = " .. vim.inspect(target_vars)
    content = content .. "\nreturn " .. vim.inspect(config.target_settings[target])

    window.set_content(content)
    window.title = "CMake-Tools settings for " .. target
    window.on_exit = nil
    window.on_save = function(str)
      local ok, val = convert_to_table(str)
      if ok then
        config.target_settings[target] = val
      end
    end
    window.open()
  end
end

---@param opt vim.api.keyset.create_user_command.command_args
---@param callback? fun(result: cmake.Result)
function cmake.run_test(opt, callback)
  callback = callback or function() end
  if utils.has_active_job(config.runner, config.executor) then
    return
  end
  if get_cmake_configuration_or_notify(callback) == nil then
    return
  end

  local project = project_context:snapshot()
  local ct = config:get_codemodel_targets()
  if not (config:has_build_directory()) or not (ct.code == Types.SUCCESS) then
    -- configure it
    return cmake.generate({ bang = false, fargs = {} }, function(result)
      if not continue_in_project(project, callback, result) then
        return
      end
      if result:is_ok() then
        if
          config:has_build_directory() and config:get_codemodel_targets().code == Types.SUCCESS
        then
          cmake.run_test(opt, callback)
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
  local test_project = project_context:snapshot(true)

  ctest.list_all_tests(build_dir, preset_name, function(all_tests)
    if not continue_in_project(test_project, callback) then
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
      if not continue_in_project(test_project, callback) then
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

      ctest.run(const.ctest_command, env, config, run_opt)
    end)
  end)
end

---@param opt cmake.RunOpts
function cmake.run_current_file(opt)
  local targets = {}
  local display_targets = {}
  local file = vim.fn.expand("%:p")
  local all_targets = config:launch_targets_with_sources()
  for i, target in ipairs(all_targets.data["sources"]) do
    if target.path:gsub("\\", "/"):lower() == file:gsub("\\", "/"):lower() then
      table.insert(targets, target.name)
      table.insert(display_targets, target.display_name)
    end
  end
  if #targets == 0 then
    return log.error("Current file is not belong to any executable.")
  end

  opt = opt or {}
  opt.args, opt.fargs = opt.fargs, nil
  if #targets == 1 then
    opt.target = targets[1]
    return cmake.run(opt)
  else
    vim.ui.select(
      display_targets,
      { prompt = "Select launch target" },
      vim.schedule_wrap(function(_, idx)
        if not idx then
          return
        end
        opt.target = targets[idx]
        return cmake.run(opt)
      end)
    )
  end
end

---@param opt vim.api.keyset.create_user_command.command_args
function cmake.build_current_file(opt)
  local targets = {}
  local display_targets = {}
  local file = vim.fn.expand("%:p")
  local all_targets = config:build_targets_with_sources()
  for _, target in ipairs(all_targets.data["sources"]) do
    if target.path:gsub("\\", "/"):lower() == file:gsub("\\", "/"):lower() then
      table.insert(targets, target.name)
      table.insert(display_targets, target.display_name)
    end
  end
  if #targets == 0 then
    return log.error("Current file is not belong to any library.")
  end
  if #targets == 1 then
    return cmake.build({ target = targets[1], args = opt.fargs })
  else
    vim.ui.select(
      display_targets,
      { prompt = "Select build target" },
      vim.schedule_wrap(function(_, idx)
        if not idx then
          return
        end
        return cmake.build({ target = targets[idx], args = opt.fargs })
      end)
    )
  end
end

--[[ Getters ]]
---@return Config
function cmake.get_config()
  return config
end

---@return string[]?
function cmake.get_build_target()
  return config.build_target
end

---@return string?
function cmake.get_build_target_path()
  local result = config:get_build_target()
  local target_path = result.data
  return target_path
end

---@return string?
function cmake.get_launch_target()
  return config.launch_target
end

---@return string?
function cmake.get_launch_target_path()
  local result = config:get_launch_target()
  local target_path = result.data
  return target_path
end

---@return table?
function cmake.get_model_info()
  return config:get_code_model_info()
end

---@return string[]
function cmake.get_launch_args()
  if cmake.get_launch_target() == nil then
    return {}
  end
  if
    config.target_settings[cmake.get_launch_target()]
    and config.target_settings[cmake.get_launch_target()].args
  then
    return config.target_settings[cmake.get_launch_target()].args
  end

  return {}
end

---@return table<string, string>
function cmake.get_build_environment()
  return environment.get_build_environment_table(config)
end

---@param target? string
---@return table<string, string>
function cmake.get_run_environment(target)
  return environment.get_run_environment_table(
    config,
    target and target or cmake.get_launch_target()
  )
end

---@return string?
function cmake.get_build_type()
  return config.build_type
end

---@return string?
function cmake.get_kit()
  return config.kit
end

---@return string?
function cmake.get_configure_preset()
  return config.configure_preset
end

---@return string?
function cmake.get_build_preset()
  return config.build_preset
end

---@return string?
function cmake.get_test_preset()
  return config.test_preset
end

---@return Path?
function cmake.get_build_directory()
  return config.build_directory
end

---@return boolean
function cmake.is_cmake_project()
  local result = utils.get_cmake_configuration(config.cwd)
  return result.code == Types.SUCCESS
end

---@return boolean
function cmake.has_cmake_preset()
  return Presets.exists(config.cwd)
end

---@return cmake.Result
function cmake.get_build_targets()
  return config:build_targets()
end

---@return cmake.Result
function cmake.get_launch_targets()
  return config:launch_targets()
end

---@return string[]
function cmake.get_generate_options()
  return config:generate_options()
end

---@return string[]
function cmake.get_build_options()
  return config:build_options()
end

--[[ end ]]

function cmake.configure_compile_commands()
  local action = const.cmake_compile_commands_options.action
  if action == "soft_link" then
    cmake.compile_commands_from_soft_link()
  elseif action == "copy" then
    cmake.copy_compile_commands()
  elseif action == "lsp" then
    cmake.compile_commands_from_lsp()
  end
end

function cmake.copy_compile_commands()
  if not config:has_build_directory() then
    return
  end

  local source = config:build_directory_path() .. "/compile_commands.json"
  local target = const.cmake_compile_commands_options.target
  if type(target) == "function" then
    target = target()
  end
  local destination = target .. "/compile_commands.json"
  utils.copyfile(source, destination)
end

function cmake.compile_commands_from_soft_link()
  if not config:has_build_directory() then
    return
  end

  local source = config:build_directory_path() .. "/compile_commands.json"
  local target = const.cmake_compile_commands_options.target
  if type(target) == "function" then
    target = target()
  end
  local destination = target .. "/compile_commands.json"
  utils.softlink(source, destination)
end

function cmake.compile_commands_from_lsp()
  if not config:has_build_directory() or not const.lsp_type then
    return
  end

  local get_clients = vim.lsp.get_clients or vim.lsp.get_active_clients
  for _, client in ipairs(get_clients({ name = const.lsp_type })) do
    local root = client.config.root_dir
    if root and root:gsub("\\", "/"):lower() == config.cwd:gsub("\\", "/"):lower() then
      local buffers = vim.lsp.get_buffers_by_client_id(client.id)
      if vim.fn.exists(":LspRestart") == 2 then
        vim.cmd("LspRestart " .. tostring(client.id))
      elseif vim.lsp.start and #buffers > 0 then
        local new_config = vim.deepcopy(client.config)
        if const.lsp_type == "clangd" then
          cmake.clangd_on_new_config(new_config)
        else
          cmake.ccls_on_new_config(new_config)
        end
        local id = vim.lsp.start(new_config, {
          bufnr = buffers[1],
          reuse_client = function()
            return false
          end,
        })
        if id then
          for _, buf in ipairs(buffers) do
            vim.lsp.buf_attach_client(buf, id)
          end
          vim.lsp.stop_client(client.id)
        end
      end
    end
  end
end

---@param new_config table
function cmake.clangd_on_new_config(new_config)
  const.lsp_type = "clangd"

  local arg = "--compile-commands-dir=" .. config:build_directory_path()
  for index = #new_config.cmd, 1, -1 do
    if new_config.cmd[index]:find("^%-%-compile%-commands%-dir=") then
      table.remove(new_config.cmd, index)
    end
  end
  table.insert(new_config.cmd, arg)
end

---@param new_config table
function cmake.ccls_on_new_config(new_config)
  const.lsp_type = "ccls"

  new_config.init_options.compilationDatabaseDirectory = config:build_directory_path()
end

---@param cwd_path vim.api.keyset.create_user_command.command_args
function cmake.select_cwd(cwd_path)
  if cwd_path.args == "" then
    local project = project_context:snapshot()
    vim.ui.input(
      {
        prompt = "The directory where the main CMakeLists.txt is located: \n",
        default = config.cwd,
        completion = "dir",
      },
      vim.schedule_wrap(function(input)
        if not input or not project_context:is_current(project) then
          return
        end
        --local new_path = Path:new(input)
        --if new_path:is_dir() then
        project_context:invalidate()
        config.cwd = vim.fn.resolve(input)
        cmake.register_autocmd()
        cmake.register_autocmd_provided_by_users()
        cmake.register_scratch_buffer(config.executor.name, config.runner.name)
        --	end
        cmake.generate({ bang = false, fargs = {} }, nil)
      end)
    )
  elseif cwd_path.args then
    project_context:invalidate()
    config.cwd = vim.fn.resolve(cwd_path.args)
    cmake.register_autocmd()
    cmake.register_autocmd_provided_by_users()
    cmake.register_scratch_buffer(config.executor.name, config.runner.name)
    cmake.generate({ bang = false, fargs = {} }, nil)
  end
end

---@param cwd_path vim.api.keyset.create_user_command.command_args|{ args: string }
function cmake.select_build_dir(cwd_path)
  if cwd_path.args == "" then
    local project = project_context:snapshot()
    vim.ui.input(
      {
        prompt = "The directory where the build files should locate: \n",
        default = config:no_expand_build_directory_path(),
        completion = "dir",
      },
      vim.schedule_wrap(function(input)
        if not input or not project_context:is_current(project) then
          return
        end
        --local new_path = Path:new(input)
        --if new_path:is_dir() then
        project_context:invalidate()
        config:update_build_dir(vim.fn.resolve(input), vim.fn.resolve(input))
        --	end
        cmake.generate({ bang = false, fargs = {} }, nil)
      end)
    )
  elseif cwd_path.args then
    project_context:invalidate()
    config:update_build_dir(vim.fn.resolve(cwd_path.args), vim.fn.resolve(cwd_path.args))
    cmake.generate({ bang = false, fargs = {} }, nil)
  end
end

local regenerate_id = nil
local termclose_id = nil
local vim_leave_pre_id = nil
local cwd_changed_id = nil

local group = vim.api.nvim_create_augroup("cmaketools", { clear = true })

function cmake.create_regenerate_on_save_autocmd()
  if regenerate_id then
    vim.api.nvim_del_autocmd(regenerate_id)
    regenerate_id = nil
  end
  if not const.cmake_regenerate_on_save then
    return
  end

  local cmake_files = file_picker.get_cmake_files()

  local pattern = {}
  for _, item in ipairs(cmake_files) do
    local ss = tostring(item):gsub("\\", "/")
    ss = ss:gsub("{", "\\{")
    ss = ss:gsub("}", "\\}")
    ss = ss:gsub("?", "\\?")
    ss = ss:gsub(",", "\\,")
    table.insert(pattern, config.cwd:gsub("\\", "/") .. "/" .. ss)
  end

  local cwd = config.cwd
  if require("cmake-tools.osys").iswin32 then
    cwd = config.cwd:gsub("\\", "/")
  end

  local presets_exists = config.base_settings.use_preset and Presets.exists(config.cwd)
  if presets_exists then
    for _, item in ipairs({
      "CMakePresets.json",
      "CMakeUserPresets.json",
      "cmake-presets.json",
      "cmake-user-presets.json",
    }) do
      table.insert(pattern, cwd .. "/" .. item)
    end
  else
    for _, item in ipairs({
      "CMakeVariants.json",
      "CMakeVariants.yaml",
      "cmake-variants.yaml",
      "cmake-variants.json",
      "CMakeKits.json",
      "cmake-kits.json",
    }) do
      table.insert(pattern, cwd .. "/" .. item)
    end
  end

  if #pattern ~= 0 then
    -- for cmake files
    regenerate_id = vim.api.nvim_create_autocmd("BufWritePre", {
      group = group,
      pattern = pattern,
      callback = function()
        local buf = vim.api.nvim_get_current_buf()
        -- Check if buffer is actually modified, and only if it is modified,
        -- execute the :CMakeGenerate, otherwise return. This is to avoid unnecessary regenerattion
        if vim.api.nvim_buf_get_option(buf, "modified") then
          vim.api.nvim_create_autocmd("BufWritePost", {
            group = group,
            once = true,
            buffer = buf,
            callback = function()
              cmake.generate({ bang = false, fargs = {} }, nil)
            end,
          })
        end
      end,
    })
  end
end

function cmake.register_autocmd()
  if cwd_changed_id then
    vim.api.nvim_del_autocmd(cwd_changed_id)
  end
  cwd_changed_id = vim.api.nvim_create_autocmd("DirChanged", {
    group = group,
    callback = function()
      if not project_context:switch(vim.loop.cwd()) then
        return
      end
      config = project_context.config
      if not cmake.is_cmake_project() then
        return
      end

      -- Re-register cwd-dependent autocmds for the new project
      cmake.create_regenerate_on_save_autocmd()
      cmake.register_autocmd_provided_by_users()
      cmake.register_scratch_buffer(config.executor.name, config.runner.name)
    end,
  })

  -- preload the autocmd if the following option is true. only saves cmakelists.txt files
  if cmake.is_cmake_project() then
    if termclose_id then
      vim.api.nvim_del_autocmd(termclose_id)
    end
    if vim_leave_pre_id then
      vim.api.nvim_del_autocmd(vim_leave_pre_id)
    end

    cmake.create_regenerate_on_save_autocmd()

    vim_leave_pre_id = vim.api.nvim_create_autocmd("VimLeavePre", {
      group = group,
      callback = function()
        project_context:save()
        vim.api.nvim_del_augroup_by_id(group)
      end,
    })

    if const.cmake_virtual_text_support then
      vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI" }, {
        group = group,
        callback = function(ev)
          local targets = {}
          local file = ev.file
          local all_targets = config:build_targets_with_sources()
          if
            all_targets
            and all_targets.data
            and type(all_targets.data) == "table"
            and all_targets.data["sources"]
          then
            for _, target in ipairs(all_targets.data["sources"]) do
              if target.path:gsub("\\", "/"):lower() == file:gsub("\\", "/"):lower() then
                table.insert(targets, { name = target.name, type = target.type })
              end
            end
            hints.show(ev.buf, targets)
          end
        end,
      })
    end
  end
end

function cmake.register_autocmd_provided_by_users()
  if cmake.is_cmake_project() then
    vim.api.nvim_exec_autocmds("User", { pattern = "CMakeToolsEnterProject" })
  end
end

---@param executor string
---@param runner string
function cmake.register_scratch_buffer(executor, runner)
  if cmake.is_cmake_project() and const.cmake_use_scratch_buffer then
    vim.schedule(function()
      scratch.create(executor, runner)
    end)
  end
end

function cmake.register_dap_function()
  -- Debug execuable targets
  ---@param opt cmake.CommandOpts
  ---@param callback? fun(result: cmake.Result)
  function cmake.debug(opt, callback)
    callback = callback or function() end
    local project = project_context:snapshot()
    -- nvim-dap may be loaded after cmake-tools, so require it lazily
    local has_nvim_dap, dap = pcall(require, "dap")
    if not has_nvim_dap then
      return log.error("nvim-dap is required for debugging, but it could not be loaded")
    end

    if utils.has_active_job(config.runner, config.executor) then
      return
    end

    local env = environment.get_run_environment_table(
      config,
      opt.target and opt.target or config.launch_target
    )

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
      return cmake.select_build_type(function(result)
        if not continue_in_project(project, callback, result) then
          return
        end
        if result:is_ok() then
          cmake.debug(opt, callback)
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
      return cmake.build({ target = opt.target }, function(build_result)
        if not continue_in_project(project, callback, build_result) then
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
          cwd = cmake.get_launch_path(opt.target),
          args = opt.args and opt.args
            or utils.get_nested(config, "target_settings", opt.target, "args")
            or {},
          env = env,
          initCommands = initCmds,
        }
        -- close cmake console
        cmake.close_executor()
        dap.run(vim.tbl_extend("force", dap_config, const.cmake_dap_configuration))
      end)
    else
      local result = config:get_launch_target()
      local result_code = result.code

      if result_code == Types.NOT_CONFIGURED or result_code == Types.CANNOT_FIND_CODEMODEL_FILE then
        -- Configure it
        return cmake.generate({ bang = false, fargs = utils.deepcopy(opt.fargs) }, function(result)
          if not continue_in_project(project, callback, result) then
            return
          end
          if result:is_ok() then
            cmake.debug(opt, callback)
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
        return cmake.select_launch_target(false, function(result)
          if not continue_in_project(project, callback, result) then
            return
          end
          if result:is_ok() then
            cmake.debug(opt, callback)
          else
            callback(result)
          end
        end),
          true
      else -- if result_code == Types.SELECTED_LAUNCH_TARGET_NOT_BUILT then
        -- Build select launch target every time
        return cmake.build(
          { target = config.launch_target, fargs = utils.deepcopy(opt.fargs) },
          function(build_result)
            if not continue_in_project(project, callback, build_result) then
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
              cwd = cmake.get_launch_path(cmake.get_launch_target()),
              args = cmake:get_launch_args(),
              env = env,
              initCommands = initCmds,
            }
            -- close cmake console
            cmake.close_executor()
            dap.run(vim.tbl_extend("force", dap_config, const.cmake_dap_configuration))
          end
        )
      end
    end
  end

  ---@param opt vim.api.keyset.create_user_command.command_args
  ---@param callback? fun(result: cmake.Result)
  function cmake.quick_debug(opt, callback)
    callback = callback or function() end
    local project = project_context:snapshot()
    -- if no target was supplied, query via ui select
    if opt.fargs[1] == nil then
      if utils.has_active_job(config.runner, config.executor) then
        return
      end

      if not (config:has_build_directory()) then
        -- configure it
        return cmake.generate({ bang = false, fargs = {} }, function(result)
          if not continue_in_project(project, callback, result) then
            return
          end
          if result:is_ok() then
            cmake.quick_debug(opt, callback)
          else
            callback(result)
          end
        end)
      end

      local targets_res = config:launch_targets()
      local targets, display_targets = targets_res.data.targets, targets_res.data.display_targets

      vim.ui.select(
        display_targets,
        { prompt = "Select target to debug" },
        vim.schedule_wrap(function(_, idx)
          if not continue_in_project(project, callback) then
            return
          end
          if not idx then
            return
          end
          cmake.debug({ target = targets[idx] }, callback)
        end)
      )
    else
      local target = table.remove(opt.fargs, 1)
      cmake.debug({ target = target, args = opt.fargs }, callback)
    end
  end

  ---@param opt vim.api.keyset.create_user_command.command_args
  function cmake.debug_current_file(opt)
    local targets = {}
    local display_targets = {}
    local file = vim.fn.expand("%:p")
    local all_targets = config:launch_targets_with_sources()
    for _, target in ipairs(all_targets.data["sources"]) do
      if target.path:gsub("\\", "/"):lower() == file:gsub("\\", "/"):lower() then
        table.insert(targets, target.name)
        table.insert(display_targets, target.display_name)
      end
    end
    if #targets == 1 then
      return cmake.debug({ target = targets[1], args = opt.fargs })
    else
      vim.ui.select(
        display_targets,
        { prompt = "Select launch target" },
        vim.schedule_wrap(function(_, idx)
          if not idx then
            return
          end
          return cmake.debug({ target = targets[idx], args = opt.fargs })
        end)
      )
    end
  end

  --- CMake debug
  vim.api.nvim_create_user_command(
    "CMakeDebug", -- name
    cmake.debug, -- command
    { -- opts
      nargs = "*",
      desc = "CMake debug",
    }
  )

  --- CMake quick debug
  vim.api.nvim_create_user_command(
    "CMakeQuickDebug", -- name
    cmake.quick_debug, -- command
    { -- opts
      nargs = "*",
      desc = "CMake quick debug",
    }
  )

  --- CMake debug current file
  vim.api.nvim_create_user_command(
    "CMakeDebugCurrentFile", -- name
    cmake.debug_current_file, -- command
    { -- opts
      nargs = "*",
      desc = "CMake debug current file",
    }
  )
end

function cmake.register_telescope_function()
  local has_telescope, telescope = pcall(require, "telescope")
  if has_telescope then
    telescope.load_extension("cmake_tools")

    ---@param opt vim.api.keyset.create_user_command.command_args
    function cmake.show_target_files(opt)
      -- if no target was supplied, query via ui select
      if opt.fargs[1] == nil then
        if utils.has_active_job(config.runner, config.executor) then
          return
        end

        if not (config:has_build_directory()) then
          -- configure it
          return cmake.generate({ bang = false, fargs = {} }, function()
            cmake.show(opt)
          end)
        end

        local targets_res = config:build_targets()
        local targets, display_targets = targets_res.data.targets, targets_res.data.display_targets

        for idx, v in ipairs(targets) do
          if v == "all" then -- this default target does not exist in the code model
            table.remove(targets, idx)
            table.remove(display_targets, idx)
          end
        end

        vim.ui.select(
          display_targets,
          { prompt = "Select target to inspect" },
          vim.schedule_wrap(function(_, idx)
            if not idx then
              return
            end
            file_picker.show_target_files(targets[idx])
          end)
        )
      else
        file_picker.show_target_files(opt.fargs[1])
      end
    end

    --- CMake show files
    vim.api.nvim_create_user_command(
      "CMakeShowTargetFiles", -- name
      cmake.show_target_files, -- command
      { -- opts
        nargs = "*",
        desc = "CMake show cmake model files or target",
      }
    )
  end
end

return cmake
