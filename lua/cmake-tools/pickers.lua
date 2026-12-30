local Path = require("cmake-tools.fs_path")
local utils = require("cmake-tools.utils")
local Types = require("cmake-tools.types")
local variants = require("cmake-tools.variants")
local kits = require("cmake-tools.kits")
local Presets = require("cmake-tools.presets")
local log = require("cmake-tools.log")
local file_picker = require("cmake-tools.file_picker")
local Result = require("cmake-tools.result")
local Workflow = require("cmake-tools.workflow")

local M = {}

local function default_generate_callback(api)
  return function(result)
    if result:is_ok() then
      api.generate({ bang = false, fargs = {} }, nil)
    end
  end
end

---@param context cmake.ProjectContext
---@param api table
---@param current_context fun(): cmake.ProjectContext
---@param callback? fun(result: cmake.Result)
function M.select_build_type(context, api, current_context, callback)
  callback = type(callback) == "function" and callback or default_generate_callback(api)
  local config = context.config
  if Workflow.check_active_job(config, callback) then
    return
  end
  if Workflow.get_configuration(config, callback) == nil then
    return
  end

  local _, types = variants.get(context.settings.cmake_variants_message, config.cwd)
  for idx, variant_type in ipairs(types) do
    if variant_type == config.build_type then
      table.insert(types, 1, table.remove(types, idx))
      break
    end
  end

  local project = context:snapshot()
  vim.ui.select(
    types,
    {
      prompt = "Select build type",
      format_item = function(item)
        return item.short .. item.long
      end,
    },
    vim.schedule_wrap(function(build_type)
      if not Workflow.continue_in_project(current_context(), project, callback) then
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

---@param context cmake.ProjectContext
---@param api table
---@param current_context fun(): cmake.ProjectContext
---@param callback? fun(result: cmake.Result)
function M.select_kit(context, api, current_context, callback)
  callback = type(callback) == "function" and callback or default_generate_callback(api)
  local config = context.config
  if Workflow.check_active_job(config, callback) then
    return
  end
  if Workflow.get_configuration(config, callback) == nil then
    return
  end

  local cmake_kits = kits.get(context.settings.cmake_kits_path, config.cwd)
  if cmake_kits then
    for idx, kit in ipairs(cmake_kits) do
      if kit == config.kit then
        table.insert(cmake_kits, 1, table.remove(cmake_kits, idx))
        break
      end
    end

    local project = context:snapshot()
    vim.ui.select(
      cmake_kits,
      { prompt = "Select cmake kits" },
      vim.schedule_wrap(function(kit)
        if not Workflow.continue_in_project(current_context(), project, callback) then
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

---@param context cmake.ProjectContext
---@param api table
---@param current_context fun(): cmake.ProjectContext
---@param callback? fun(result: cmake.Result)
function M.select_configure_preset(context, api, current_context, callback)
  callback = type(callback) == "function" and callback or default_generate_callback(api)
  local config = context.config
  if Workflow.check_active_job(config, callback) then
    return
  end
  if Workflow.get_configuration(config, callback) == nil then
    return
  end

  if Presets.exists(config.cwd) then
    local presets = Presets:parse(config.cwd)
    local configure_preset_names = presets:get_configure_preset_names()
    local format_preset_name = function(p_name)
      local p = presets:get_configure_preset(p_name)
      return p.displayName or p.name
    end
    local project = context:snapshot()
    vim.ui.select(
      configure_preset_names,
      {
        prompt = "Select cmake configure presets",
        format_item = format_preset_name,
      },
      vim.schedule_wrap(function(choice)
        if not Workflow.continue_in_project(current_context(), project, callback) then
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

---@param context cmake.ProjectContext
---@param api table
---@param current_context fun(): cmake.ProjectContext
---@param callback? fun(result: cmake.Result)
function M.select_test_preset(context, api, current_context, callback)
  callback = type(callback) == "function" and callback or default_generate_callback(api)
  local config = context.config
  if Workflow.check_active_job(config, callback) then
    return
  end
  if Workflow.get_configuration(config, callback) == nil then
    return
  end

  if Presets.exists(config.cwd) then
    local presets = Presets:parse(config.cwd)
    local test_preset_names = presets:get_test_preset_names()
    local format_preset_name = function(p_name)
      local p = presets:get_test_preset(p_name)
      return p.displayName or p.name
    end
    local project = context:snapshot()
    vim.ui.select(
      test_preset_names,
      {
        prompt = "Select cmake test preset",
        format_item = format_preset_name,
      },
      vim.schedule_wrap(function(choice)
        if not Workflow.continue_in_project(current_context(), project, callback) then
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

---@param context cmake.ProjectContext
---@param api table
---@param current_context fun(): cmake.ProjectContext
---@param callback? fun(result: cmake.Result)
function M.select_build_preset(context, api, current_context, callback)
  callback = type(callback) == "function" and callback or default_generate_callback(api)
  local config = context.config
  if Workflow.check_active_job(config, callback) then
    return
  end
  if Workflow.get_configuration(config, callback) == nil then
    return
  end

  if Presets.exists(config.cwd) then
    local presets = Presets:parse(config.cwd)
    local build_preset_names =
      presets:get_build_preset_names({ include_disabled = config:show_disabled_build_presets() })
    local format_preset_name = function(p_name)
      local p = presets:get_build_preset(p_name)
      return p.displayName or p.name
    end
    local project = context:snapshot()
    vim.ui.select(
      build_preset_names,
      { prompt = "Select cmake build presets", format_item = format_preset_name },
      vim.schedule_wrap(function(choice)
        if not Workflow.continue_in_project(current_context(), project, callback) then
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

---@param context cmake.ProjectContext
---@param api table
---@param current_context fun(): cmake.ProjectContext
---@param regenerate boolean
---@param callback? fun(result: cmake.Result)
function M.select_build_target(context, api, current_context, regenerate, callback)
  local config = context.config
  callback = type(callback) == "function" and callback or function(_) end
  local project = context:snapshot()
  if not (config:has_build_directory()) then
    return api.generate({ bang = false, fargs = {} }, function(result)
      if not Workflow.continue_in_project(current_context(), project, callback, result) then
        return
      end
      if result:is_ok() then
        api.select_build_target(true, callback)
      else
        callback(result)
      end
    end)
  end

  local targets_res = config:build_targets()

  if targets_res.code ~= Types.SUCCESS then
    if not regenerate then
      callback(targets_res)
      return
    else
      return api.generate({ bang = true, fargs = {} }, function(result)
        if not Workflow.continue_in_project(current_context(), project, callback, result) then
          return
        end
        if result:is_ok() then
          api.select_build_target(false, callback)
        else
          callback(result)
        end
      end)
    end
  end
  local targets, display_targets = targets_res.data.targets, targets_res.data.display_targets
  vim.ui.select(
    display_targets,
    { prompt = "Select build target" },
    vim.schedule_wrap(function(_, idx)
      if not Workflow.continue_in_project(current_context(), project, callback) then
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

---@param context cmake.ProjectContext
---@param api table
---@param current_context fun(): cmake.ProjectContext
---@param callback? fun(result: cmake.Result)
function M.get_cmake_launch_targets(context, api, current_context, callback)
  local config = context.config
  callback = type(callback) == "function" and callback or function() end
  local project = context:snapshot()
  if not (config:has_build_directory()) then
    return api.generate({ bang = false, fargs = {} }, function(result)
      if not Workflow.continue_in_project(current_context(), project, callback, result) then
        return
      end
      if result:is_ok() then
        api.get_cmake_launch_targets(callback)
      else
        callback(result)
      end
    end)
  end

  callback(config:launch_targets())
end

---@param context cmake.ProjectContext
---@param api table
---@param current_context fun(): cmake.ProjectContext
---@param regenerate boolean
---@param callback? fun(result: cmake.Result)
function M.select_launch_target(context, api, current_context, regenerate, callback)
  local config = context.config
  callback = type(callback) == "function" and callback or function(_) end
  local project = context:snapshot()
  if not (config:has_build_directory()) then
    return api.generate({ bang = false, fargs = {} }, function(result)
      if not Workflow.continue_in_project(current_context(), project, callback, result) then
        return
      end
      if result:is_ok() then
        api.select_launch_target(true, callback)
      else
        callback(result)
      end
    end)
  end

  local targets_res = config:launch_targets()

  if targets_res.code ~= Types.SUCCESS then
    if not regenerate then
      callback(targets_res)
      return
    else
      return api.generate({ bang = true, fargs = {} }, function(result)
        if not Workflow.continue_in_project(current_context(), project, callback, result) then
          return
        end
        if result:is_ok() then
          api.select_launch_target(false, callback)
        else
          callback(result)
        end
      end)
    end
  end
  local targets, display_targets = targets_res.data.targets, targets_res.data.display_targets

  vim.ui.select(
    display_targets,
    { prompt = "Select launch target" },
    vim.schedule_wrap(function(_, idx)
      if not Workflow.continue_in_project(current_context(), project, callback) then
        return
      end
      if not idx then
        callback(Result:new_error(Types.NOT_SELECT_LAUNCH_TARGET, "No target selected: cancelled"))
        return
      end
      config.launch_target = targets[idx]
      callback(Result:new(Types.SUCCESS, config.launch_target, nil))
    end)
  )
end

---@param context cmake.ProjectContext
---@param api table
---@param current_context fun(): cmake.ProjectContext
---@param cwd_path vim.api.keyset.create_user_command.command_args
function M.select_cwd(context, api, current_context, cwd_path)
  local config = context.config
  if cwd_path.args == "" then
    local project = context:snapshot()
    vim.ui.input(
      {
        prompt = "The directory where the main CMakeLists.txt is located: \n",
        default = config.cwd,
        completion = "dir",
      },
      vim.schedule_wrap(function(input)
        if not input or not current_context():is_current(project) then
          return
        end
        context:invalidate()
        config.cwd = vim.fn.resolve(input)
        api.register_autocmd()
        api.register_autocmd_provided_by_users()
        api.register_scratch_buffer(config.executor.name, config.runner.name)
        api.generate({ bang = false, fargs = {} }, nil)
      end)
    )
  elseif cwd_path.args then
    context:invalidate()
    config.cwd = vim.fn.resolve(cwd_path.args)
    api.register_autocmd()
    api.register_autocmd_provided_by_users()
    api.register_scratch_buffer(config.executor.name, config.runner.name)
    api.generate({ bang = false, fargs = {} }, nil)
  end
end

---@param context cmake.ProjectContext
---@param api table
---@param current_context fun(): cmake.ProjectContext
---@param cwd_path vim.api.keyset.create_user_command.command_args|{ args: string }
function M.select_build_dir(context, api, current_context, cwd_path)
  local config = context.config
  if cwd_path.args == "" then
    local project = context:snapshot()
    vim.ui.input(
      {
        prompt = "The directory where the build files should locate: \n",
        default = config:no_expand_build_directory_path(),
        completion = "dir",
      },
      vim.schedule_wrap(function(input)
        if not input or not current_context():is_current(project) then
          return
        end
        context:invalidate()
        config:update_build_dir(vim.fn.resolve(input), vim.fn.resolve(input))
        api.generate({ bang = false, fargs = {} }, nil)
      end)
    )
  elseif cwd_path.args then
    context:invalidate()
    config:update_build_dir(vim.fn.resolve(cwd_path.args), vim.fn.resolve(cwd_path.args))
    api.generate({ bang = false, fargs = {} }, nil)
  end
end

local function collect_current_file_targets(all_targets, file)
  local targets = {}
  local display_targets = {}
  local normalized_file = Path.key(file)
  for _, target in ipairs(all_targets.data["sources"]) do
    if Path.key(target.path) == normalized_file then
      table.insert(targets, target.name)
      table.insert(display_targets, target.display_name)
    end
  end
  return targets, display_targets
end

---@param context cmake.ProjectContext
---@param api table
---@param current_context fun(): cmake.ProjectContext
---@param opt cmake.RunOpts
function M.run_current_file(context, api, current_context, opt)
  local config = context.config
  local file = vim.fn.expand("%:p")
  local all_targets = config:launch_targets_with_sources()
  if not all_targets:is_ok() then
    return log.error(all_targets.message)
  end
  local targets, display_targets = collect_current_file_targets(all_targets, file)
  if #targets == 0 then
    return log.error("Current file is not belong to any executable.")
  end

  opt = opt or {}
  opt.args, opt.fargs = opt.fargs, nil
  if #targets == 1 then
    opt.target = targets[1]
    return api.run(opt)
  end

  local project = context:snapshot()
  vim.ui.select(
    display_targets,
    { prompt = "Select launch target" },
    vim.schedule_wrap(function(_, idx)
      if not idx or not current_context():is_current(project) then
        return
      end
      opt.target = targets[idx]
      return api.run(opt)
    end)
  )
end

---@param context cmake.ProjectContext
---@param api table
---@param current_context fun(): cmake.ProjectContext
---@param opt vim.api.keyset.create_user_command.command_args
function M.build_current_file(context, api, current_context, opt)
  local config = context.config
  local file = vim.fn.expand("%:p")
  local all_targets = config:build_targets_with_sources()
  if not all_targets:is_ok() then
    return log.error(all_targets.message)
  end
  local targets, display_targets = collect_current_file_targets(all_targets, file)
  if #targets == 0 then
    return log.error("Current file is not belong to any library.")
  end
  if #targets == 1 then
    return api.build({ target = targets[1], args = opt.fargs })
  end

  local project = context:snapshot()
  vim.ui.select(
    display_targets,
    { prompt = "Select build target" },
    vim.schedule_wrap(function(_, idx)
      if not idx or not current_context():is_current(project) then
        return
      end
      return api.build({ target = targets[idx], args = opt.fargs })
    end)
  )
end

---@param context cmake.ProjectContext
---@param api table
---@param current_context fun(): cmake.ProjectContext
---@param opt vim.api.keyset.create_user_command.command_args
function M.debug_current_file(context, api, current_context, opt)
  local config = context.config
  local file = vim.fn.expand("%:p")
  local all_targets = config:launch_targets_with_sources()
  if not all_targets:is_ok() then
    return log.error(all_targets.message)
  end
  local targets, display_targets = collect_current_file_targets(all_targets, file)
  if #targets == 0 then
    return log.error("Current file is not belong to any executable.")
  end
  if #targets == 1 then
    return api.debug({ target = targets[1], args = opt.fargs })
  end

  local project = context:snapshot()
  vim.ui.select(
    display_targets,
    { prompt = "Select launch target" },
    vim.schedule_wrap(function(_, idx)
      if not idx or not current_context():is_current(project) then
        return
      end
      return api.debug({ target = targets[idx], args = opt.fargs })
    end)
  )
end

---@param context cmake.ProjectContext
---@param api table
---@param current_context fun(): cmake.ProjectContext
---@param opt vim.api.keyset.create_user_command.command_args
function M.show_target_files(context, api, current_context, opt)
  local config = context.config
  if opt.fargs[1] == nil then
    if utils.has_active_job(config.runner, config.executor) then
      return
    end

    local project = context:snapshot()
    if not (config:has_build_directory()) then
      return api.generate({ bang = false, fargs = {} }, function(result)
        if result:is_ok() and current_context():is_current(project) then
          api.show_target_files(opt)
        end
      end)
    end

    local targets_res = config:build_targets()
    if not targets_res:is_ok() then
      return
    end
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
        if not idx or not current_context():is_current(project) then
          return
        end
        file_picker.show_target_files(targets[idx], config)
      end)
    )
  else
    file_picker.show_target_files(opt.fargs[1], config)
  end
end

return M
