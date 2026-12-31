-- CMake File API filesystem and JSON boundary.
local Path = require("cmake-tools.fs_path")
local Result = require("cmake-tools.result")
local Types = require("cmake-tools.types")

local M = {}

local function scan_dir(directory, pattern)
  local results = {}
  local handle = vim.uv.fs_scandir(directory)
  if not handle then
    return results
  end
  while true do
    local name = vim.uv.fs_scandir_next(handle)
    if not name then
      break
    end
    if name:match(pattern) then
      table.insert(results, (Path:new(directory) / name).filename)
    end
  end
  table.sort(results)
  return results
end

--- CMake publishes new reply/index filenames on regeneration. A directory
--- timestamp avoids scanning or decoding the whole model on each cursor move.
function M.revision(reply_directory)
  local stat = vim.uv.fs_stat(Path:new(reply_directory).filename)
  if not stat then
    return nil
  end
  return table.concat({ stat.mtime.sec, stat.mtime.nsec, stat.ctime.sec, stat.ctime.nsec }, ":")
end

function M.generate_query_files(directory)
  local query_directory = Path:new(directory)
  if not query_directory:mkdir({ parents = true }) then
    return Result:new(Types.CANNOT_CREATE_DIRECTORY, false, "cannot create directory")
  end

  local codemodel_file = query_directory / "codemodel-v2"
  if not codemodel_file:is_file() then
    if not codemodel_file:touch() then
      return Result:new(
        Types.CANNOT_CREATE_CODEMODEL_QUERY_FILE,
        nil,
        "Unable to create file " .. codemodel_file.filename
      )
    end
  end

  local cmakeFiles_file = query_directory / "cmakeFiles-v1"
  if not cmakeFiles_file:is_file() then
    if not cmakeFiles_file:touch() then
      return Result:new(
        Types.CANNOT_CREATE_CODEMODEL_QUERY_FILE,
        nil,
        "Unable to create file " .. cmakeFiles_file.filename
      )
    end
  end

  return Result:new(Types.SUCCESS, true, "yeah, that could be")
end

local function read_reply(path)
  local ok, data = pcall(function()
    return vim.json.decode(Path:new(path):read())
  end)
  if ok and type(data) == "table" then
    return data
  end
end

-- A File API reference is a filename inside the reply directory, not a path.
local function read_reference(directory, entry)
  if type(entry) ~= "table" or type(entry.jsonFile) ~= "string" then
    return nil
  end
  local filename = entry.jsonFile
  if filename == "" or filename == "." or filename == ".." or filename:find("[/\\:]") then
    return nil
  end
  return read_reply((directory / filename).filename)
end

---@param directory Path
---@return table<string, cmake.Value>? index
---@return boolean has_index
local function read_latest_index(directory)
  local indexes = scan_dir(directory.filename, "^index%-.*%.json$")
  if #indexes == 0 then
    return nil, false
  end
  return read_reply(indexes[#indexes]), true
end

local function find_reply(directory, kind, version)
  local index, has_index = read_latest_index(directory)
  if has_index then
    if not index or type(index.reply) ~= "table" then
      return nil
    end
    return read_reference(directory, index.reply[kind .. "-v" .. version])
  end
  local files = scan_dir(directory.filename, "^" .. kind)
  return files[1] and read_reply(files[1])
end

---@return cmake.Result
function M.get_cmake_files(reply_directory)
  local directory = Path:new(reply_directory)
  if not directory:exists() then
    return Result:new(Types.NOT_CONFIGURED, nil, "Configure fail")
  end
  local reply = find_reply(directory, "cmakeFiles", 1)
  if not reply or type(reply.inputs) ~= "table" then
    return Result:new(Types.CANNOT_FIND_CODEMODEL_FILE, nil, "Missing or invalid cmakeFiles reply")
  end
  return Result:new(Types.SUCCESS, reply.inputs, "find it")
end

local function target_references(targets)
  if not vim.islist(targets) then
    return Result:new_error(Types.CANNOT_FIND_CODEMODEL_FILE, "Invalid target list")
  end
  for _, target in ipairs(targets) do
    if type(target) ~= "table" or type(target.name) ~= "string" then
      return Result:new_error(Types.CANNOT_FIND_CODEMODEL_FILE, "Invalid target reference")
    end
  end
  return Result:new(Types.SUCCESS, targets, "find it")
end

---@param configurations table<integer, table<string, cmake.Value>>
---@param name? string
---@return table<string, cmake.Value>?
local function match_configuration(configurations, name)
  if type(name) ~= "string" or name == "" then
    return nil
  end
  for _, configuration in ipairs(configurations) do
    if
      type(configuration) == "table"
      and configuration.name == name
      and type(configuration.targets) == "table"
    then
      return configuration
    end
  end
  local lower_name = name:lower()
  for _, configuration in ipairs(configurations) do
    if
      type(configuration) == "table"
      and type(configuration.name) == "string"
      and configuration.name:lower() == lower_name
      and type(configuration.targets) == "table"
    then
      return configuration
    end
  end
  return nil
end

---@param reply_directory Path|string
---@param build_type? string
---@param fallback_build_type? string
---@return cmake.Result
function M.get_codemodel_targets(reply_directory, build_type, fallback_build_type)
  local directory = Path:new(reply_directory)
  if not directory:exists() then
    return Result:new(Types.NOT_CONFIGURED, nil, "Configure fail")
  end
  local reply = find_reply(directory, "codemodel", 2)
  local configurations = reply and reply.configurations
  if type(configurations) == "table" and #configurations > 0 then
    local matched = match_configuration(configurations, build_type)
      or match_configuration(configurations, fallback_build_type)
    if matched then
      return target_references(matched.targets)
    end
    if type(configurations[1]) == "table" and type(configurations[1].targets) == "table" then
      return target_references(configurations[1].targets)
    end
  end
  return Result:new(Types.CANNOT_FIND_CODEMODEL_FILE, nil, "Missing or invalid codemodel reply")
end

---@param reply_directory Path
---@param codemodel_target cmake.TargetReference
---@return cmake.Target?
function M.get_target_info(reply_directory, codemodel_target)
  local data = read_reference(Path:new(reply_directory), codemodel_target)
  if not data or type(data.name) ~= "string" or type(data.type) ~= "string" then
    return nil
  end
  if data.artifacts ~= nil then
    if type(data.artifacts) ~= "table" or not vim.islist(data.artifacts) then
      return nil
    end
    for _, artifact in ipairs(data.artifacts) do
      if type(artifact) ~= "table" or type(artifact.path) ~= "string" then
        return nil
      end
    end
  end
  return data
end

---@param reply_directory Path|string
---@return cmake.FileApiGenerator?
function M.get_generator(reply_directory)
  local directory = Path:new(reply_directory)
  if not directory:exists() then
    return nil
  end
  local index = read_latest_index(directory)
  if not index or type(index.cmake) ~= "table" then
    return nil
  end
  local generator = index.cmake.generator
  if type(generator) ~= "table" or type(generator.name) ~= "string" or generator.name == "" then
    return nil
  end
  local platform = nil
  if type(generator.platform) == "string" and generator.platform ~= "" then
    platform = generator.platform
  end
  return {
    name = generator.name,
    multiConfig = generator.multiConfig == true,
    platform = platform,
  }
end

return M
