local utils = require("cmake-tools.utils")
local Types = require("cmake-tools.types")
local log = require("cmake-tools.log")
local window = require("cmake-tools.window")

local M = {}

---@param path string
---@param vars table<string, string|number|table>
---@return string
function M.substitute_path(path, vars)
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

---@param context cmake.ProjectContext
---@return cmake.BaseVars
function M.get_base_vars(context)
  ---@class cmake.BaseVars
  local vars = { dir = {} }

  vars.dir.build = context.config:build_directory_path() .. "/"
  vars.dir.binary = "${dir.binary}"
  return vars
end

---@param context cmake.ProjectContext
---@param target string
---@return cmake.BaseVars?
function M.get_target_vars(context, target)
  local config = context.config
  local vars = M.get_base_vars(context)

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

---@param context cmake.ProjectContext
---@param api table
---@param target string
---@return string
function M.get_launch_path(context, api, target)
  local config = context.config
  local model = config:get_code_model_info()[target]
  local result = config:get_launch_target_from_info(model)
  local target_path = result.data

  local launch_path = vim.fn.fnamemodify(target_path, ":h")

  if config.base_settings.working_dir and type(config.base_settings.working_dir) == "string" then
    launch_path = api.substitute_path(config.base_settings.working_dir, api.get_target_vars(target))
  end

  if
    config.target_settings[target]
    and config.target_settings[target].working_dir
    and type(config.target_settings[target].working_dir) == "string"
  then
    launch_path = config.target_settings[target].working_dir
    launch_path = api.substitute_path(launch_path, api.get_target_vars(target))
  end

  return launch_path
end

---@param str string
---@return boolean ok
---@return table? value
local function convert_to_table(str)
  -- Do a roundtrip in an empty global environment to strip unsupported values like functions.
  local fn = loadstring(str)
  if not fn then
    return false
  end
  setfenv(fn, {})

  local ok, value = pcall(fn)
  if not ok then
    return false
  end

  local inspect_ok, inspected = pcall(vim.inspect, value)
  if not inspect_ok then
    return false
  end

  local roundtrip = loadstring("return " .. inspected)
  if not roundtrip then
    return false
  end
  setfenv(roundtrip, {})

  local rt_ok, rt_value = pcall(roundtrip)
  if not rt_ok then
    return false
  end

  return true, rt_value
end

---@param context cmake.ProjectContext
---@param api table
function M.settings(context, api)
  local config = context.config
  if utils.has_active_job(config.runner, config.executor) then
    return
  end

  local result = utils.get_cmake_configuration(config.cwd)
  if result.code ~= Types.SUCCESS then
    return log.error(result.message)
  end

  if not window.is_open() then
    local prev_build_dir = config.base_settings.build_dir
    local content = "local vars = " .. vim.inspect(api.get_base_vars())
    content = content .. "\nreturn " .. vim.inspect(config.base_settings)

    local snapshot = context:snapshot(true)
    window.set_content(content)
    window.title = "CMake-Tools base settings"
    window.on_save = function(str)
      if not context:is_current(snapshot) then
        return
      end
      local ok, val = convert_to_table(str)
      if ok then
        config.base_settings = val
      end
    end

    window.on_exit = function(str)
      if not context:is_current(snapshot) then
        return
      end
      local ok, val = convert_to_table(str)
      if ok then
        config.base_settings = val
        if prev_build_dir ~= config.base_settings.build_dir then
          api.select_build_dir({ args = config.base_settings.build_dir })
        end
      end
    end
    window.open()
  end
end

---@param context cmake.ProjectContext
---@param api table
---@param opt vim.api.keyset.create_user_command.command_args
function M.target_settings(context, api, opt)
  local config = context.config
  if utils.has_active_job(config.runner, config.executor) then
    return
  end

  local result = utils.get_cmake_configuration(config.cwd)
  if result.code ~= Types.SUCCESS then
    return log.error(result.message)
  end

  local target = opt.fargs[1] or api.get_launch_target()

  if target == nil then
    log.warn("No launch target selected!")
    return
  end

  if not window.is_open() then
    if not config.target_settings[target] then
      config.target_settings[target] = {}
    end

    config.target_settings[target] = vim.tbl_deep_extend("keep", config.target_settings[target], {
      args = {},
      inherit_base_environment = true,
      env = {},
    })
    local target_vars = api.get_target_vars(target)
    if not target_vars then
      log.info("Target has not been configured!")
      return
    end

    local content = "local vars = " .. vim.inspect(target_vars)
    content = content .. "\nreturn " .. vim.inspect(config.target_settings[target])

    local snapshot = context:snapshot(true)
    window.set_content(content)
    window.title = "CMake-Tools settings for " .. target
    window.on_exit = nil
    window.on_save = function(str)
      if not context:is_current(snapshot) then
        return
      end
      local ok, val = convert_to_table(str)
      if ok then
        config.target_settings[target] = val
      end
    end
    window.open()
  end
end

return M
