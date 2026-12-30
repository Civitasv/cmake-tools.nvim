local osys = require("cmake-tools.osys")
local utils = require("cmake-tools.utils")
local log = require("cmake-tools.log")

local default_config
local migrated = false

---@param path string
---@return string
local function normalize(path)
  if osys.iswin32 then
    return (path:gsub("/", "\\"))
  end
  return path
end

local session_dir = normalize(vim.fn.stdpath("data") .. "/cmake_tools_nvim/")

local session = {}

--- Move a file, falling back to copy when rename cannot cross filesystems
---@param src string
---@param dst string
---@return boolean success
local function move_file(src, dst)
  if vim.fn.rename(src, dst) == 0 then
    return true
  end

  local input = io.open(src, "rb")
  if not input then
    return false
  end
  local contents = input:read("*a")
  input:close()

  local output = io.open(dst, "wb")
  if not output then
    return false
  end
  output:write(contents)
  output:close()

  return true
end

--- Migrate session files from the legacy cache directory to the new stdpath location
local function migrate_legacy_cache()
  -- TODO: this can be dropped after a grace period, maybe
  local old_dir
  if osys.iswin32 then
    old_dir = normalize(vim.fn.expand("~") .. "/AppData/Local/cmake_tools_nvim/")
  else
    old_dir = normalize(vim.fn.expand("~") .. "/.cache/cmake_tools_nvim/")
  end

  if not utils.file_exists(old_dir) then
    return
  end

  if not utils.file_exists(session_dir) then
    utils.mkdir(session_dir)
  end

  local failed = 0
  local files = vim.fn.glob(old_dir .. "*", false, true)
  for _, file in ipairs(files) do
    local filename = vim.fn.fnamemodify(normalize(file), ":t")
    local new_path = session_dir .. filename
    -- a file already present in the new location wins, the legacy one is dropped
    if utils.file_exists(new_path) or move_file(file, new_path) then
      vim.fn.delete(file)
    else
      failed = failed + 1
    end
  end

  if failed > 0 then
    log.warn(
      failed .. " session file(s) could not be moved from " .. old_dir .. " to " .. session_dir
    )
  end

  vim.fn.delete(old_dir, "d")
end

---@param cwd string neovim working directory
---@return string
local function get_legacy_path(cwd)
  local clean_path = cwd:gsub("/", "")
  clean_path = clean_path:gsub("\\", "")
  clean_path = clean_path:gsub(":", "")
  return session_dir .. clean_path .. ".lua"
end

local function get_current_path(cwd, extension)
  local key = normalize(cwd)
  if osys.iswin32 then
    key = key:lower()
  end
  return session_dir .. vim.fn.sha256(key) .. (extension or ".json")
end

local function init_cache()
  if not migrated then
    migrated = true
    migrate_legacy_cache()
  end

  if not utils.file_exists(session_dir) then
    utils.mkdir(session_dir)
  end
end

local scalar_fields = {
  "build_directory",
  "build_type",
  "launch_target",
  "kit",
  "configure_preset",
  "env_script",
  "build_preset",
  "test_preset",
  "selected_test",
  "cwd",
}

local base_types = {
  env = "table",
  build_dir = "string",
  working_dir = "string",
  use_preset = "boolean",
  generate_options = "table",
  build_options = "table",
  show_disabled_build_presets = "boolean",
  ctest_show_labels = "boolean",
  ctest_extra_args = "table",
}

---@param value unknown
---@return boolean
local function is_string_list(value)
  if type(value) ~= "table" or not vim.islist(value) then
    return false
  end
  for _, item in ipairs(value) do
    if type(item) ~= "string" then
      return false
    end
  end
  return true
end

local function validate(data)
  if type(data) ~= "table" then
    return {}
  end
  local result = {}
  for _, key in ipairs(scalar_fields) do
    if type(data[key]) == "string" then
      result[key] = data[key]
    end
  end
  if type(data.build_target) == "string" then
    result.build_target = { data.build_target }
  elseif
    type(data.build_target) == "table"
    and vim.islist(data.build_target)
    and #data.build_target > 0
    and vim.tbl_isempty(vim.tbl_filter(function(name)
      return type(name) ~= "string"
    end, data.build_target))
  then
    result.build_target = data.build_target
  end
  for _, key in ipairs({ "variant", "target_settings" }) do
    if type(data[key]) == "table" then
      result[key] = data[key]
    end
  end
  if type(data.base_settings) == "table" then
    result.base_settings = {}
    for key, kind in pairs(base_types) do
      local value = data.base_settings[key]
      if type(value) == kind and (key ~= "ctest_extra_args" or is_string_list(value)) then
        result.base_settings[key] = value
      end
    end
  end
  return result
end

---@param cwd string neovim working directory (used as cache key)
---@return boolean
function session.exists(cwd)
  return utils.file_exists(get_current_path(cwd))
    or utils.file_exists(get_current_path(cwd, ".lua"))
    or utils.file_exists(get_legacy_path(cwd))
end

---@param cwd string neovim working directory (used as cache key)
---@return SerializedConfig raw session data, or empty table if none exists
function session.load(cwd)
  init_cache()

  local path = get_current_path(cwd)
  if utils.file_exists(path) then
    local ok, document = pcall(function()
      return vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
    end)
    if ok and type(document) == "table" and document.version == 1 then
      return validate(document.config)
    end
    log.warn("Ignoring invalid or unsupported session: " .. path)
    return {}
  end

  -- Read only the old trusted, locally generated Lua sessions for migration.
  -- No new Lua session is written. Empty environment prevents global access.
  path = get_current_path(cwd, ".lua")
  if not utils.file_exists(path) then
    path = get_legacy_path(cwd)
  end
  if utils.file_exists(path) then
    local ok, data = pcall(function()
      local chunk = assert(loadfile(path))
      setfenv(chunk, {})
      return chunk()
    end)
    if ok and type(data) == "table" then
      return validate(data)
    end
    log.warn("Ignoring invalid legacy session: " .. path)
  end

  return {}
end

---@param config Config
---@param old_config SerializedConfig
---@return Config merged config with session state applied
function session.update(config, old_config)
  if next(old_config) == nil then
    return config
  end

  old_config = vim.deepcopy(old_config)
  local mt = getmetatable(config)
  local build_directory = old_config.build_directory
  local old_build_dir = old_config.base_settings and old_config.base_settings.build_dir
  old_config.build_directory = nil

  config = vim.tbl_deep_extend("force", config, old_config)
  setmetatable(config, mt)

  if build_directory then
    config:update_build_dir(build_directory, old_build_dir)
  end

  return config
end

---@param const Const
function session.setup(const)
  local Config = require("cmake-tools.config")
  default_config = Config:new(const)
end

--- Build a table containing only the fields that differ from the defaults
---@param current Config.BaseSettings
---@param default Config.BaseSettings
---@return Config.BaseSettings? dirty only modified fields, or nil if none
local function get_dirty_fields(current, default)
  local dirty = {}
  for key, current_value in pairs(current) do
    local default_value = default[key]
    if type(current_value) == "table" and type(default_value) == "table" then
      if vim.islist(current_value) or vim.islist(default_value) then
        if not vim.deep_equal(current_value, default_value) then
          dirty[key] = current_value
        end
      else
        local dirty_sub = get_dirty_fields(current_value, default_value)
        if dirty_sub then
          dirty[key] = dirty_sub
        end
      end
    elseif current_value ~= default_value then
      dirty[key] = current_value
    end
  end
  return next(dirty) and dirty or nil
end

---@param cwd string neovim working directory (used as cache key)
---@param config Config current config to persist
function session.save(cwd, config)
  init_cache()

  local path = get_current_path(cwd)
  if utils.file_exists(path) then
    local ok, existing = pcall(function()
      return vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
    end)
    if
      ok
      and type(existing) == "table"
      and type(existing.version) == "number"
      and existing.version > 1
    then
      log.warn("Refusing to overwrite newer session version " .. existing.version .. ": " .. path)
      return
    end
  end

  local dirty_base_settings = get_dirty_fields(config.base_settings, default_config.base_settings)

  local current_build_dir = config:build_directory_path()
  local default_build_dir = default_config:build_directory_path()

  ---@class SerializedConfig
  local serialized_object = {
    build_directory = (current_build_dir ~= default_build_dir) and current_build_dir or nil,
    build_type = config.build_type,
    variant = config.variant,
    build_target = config.build_target,
    launch_target = config.launch_target,
    kit = config.kit,
    configure_preset = config.configure_preset,
    env_script = config.env_script,
    build_preset = config.build_preset,
    test_preset = config.test_preset,
    selected_test = config.selected_test,
    base_settings = dirty_base_settings,
    target_settings = config.target_settings,
    cwd = config.cwd,
  }

  local ok, contents = pcall(vim.json.encode, { version = 1, config = serialized_object })
  if not ok then
    log.warn("Cannot encode session: " .. tostring(contents))
    return
  end

  -- Write in the same directory, then atomically replace the previous session.
  local temporary = path .. "." .. vim.uv.os_getpid() .. ".tmp"
  local file, err = io.open(temporary, "wb")
  if not file then
    log.warn("Cannot write session: " .. tostring(err))
    return
  end
  local written, write_error = file:write(contents)
  local closed, close_error = file:close()
  if not written or not closed then
    vim.fn.delete(temporary)
    log.warn("Cannot write session: " .. tostring(write_error or close_error))
    return
  end
  local renamed, rename_error = vim.uv.fs_rename(temporary, path)
  if not renamed then
    vim.fn.delete(temporary)
    log.warn("Cannot replace session: " .. tostring(rename_error))
  end
end

return session
