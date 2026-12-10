-- CMake command orchestration. The public API owns the current ProjectContext;
-- workflows receive it explicitly and do not require cmake-tools.init.
local utils = require("cmake-tools.utils")
local Types = require("cmake-tools.types")
local Result = require("cmake-tools.result")
local log = require("cmake-tools.log")
local environment = require("cmake-tools.environment")
local Presets = require("cmake-tools.presets")
local Path = require("plenary.path")
local ctest = require("cmake-tools.test.ctest")

local M = {}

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
  callback = callback or function() end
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
  callback = callback or function() end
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
function M.run_test(project, opt, callback, generate, continue_in_project)
  local config = project.config
  local const = project.settings
  callback = callback or function() end
  if utils.has_active_job(config.runner, config.executor) then
    return
  end
  if M.get_configuration(config, callback) == nil then
    return
  end

  local snapshot = project:snapshot()
  local ct = config:get_codemodel_targets()
  if not (config:has_build_directory()) or not (ct.code == Types.SUCCESS) then
    -- configure it
    return generate({ bang = false, fargs = {} }, function(result)
      if not continue_in_project(snapshot, callback, result) then
        return
      end
      if result:is_ok() then
        if
          config:has_build_directory() and config:get_codemodel_targets().code == Types.SUCCESS
        then
          M.run_test(project, opt, callback, generate, continue_in_project)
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
  local test_project = project:snapshot(true)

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

return M
