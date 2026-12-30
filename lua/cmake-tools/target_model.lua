-- Build target lists and lookup maps from the Config File API reader.
local Path = require("cmake-tools.fs_path")
local Result = require("cmake-tools.result")
local Types = require("cmake-tools.types")

local M = {}

function M.invalid_reply()
  return Result:new_error(Types.CANNOT_FIND_CODEMODEL_FILE, "Missing or invalid target reply")
end

---Resolve File API paths relative to their documented root only when needed.
function M.resolve_path(root, path)
  local value = Path:new(path)
  if value:is_absolute() then
    return value
  end
  return Path:new(root) / value
end

---@param config Config
---@param opt {has_all:boolean,only_executable:boolean,query_sources?:boolean}
---@return cmake.Result
function M.list(config, opt)
  local targets, display_targets, paths, abs_paths = {}, {}, {}, {}
  local sources = {}
  if opt.has_all then
    table.insert(targets, "all")
    table.insert(display_targets, "all")
  end
  local codemodel_targets = config:get_codemodel_targets()
  if codemodel_targets.code ~= Types.SUCCESS then
    return codemodel_targets
  end

  local references = codemodel_targets.data
  ---@cast references cmake.TargetReference[]
  for _, target in ipairs(references) do
    local target_info = config:get_code_model_target_info(target)
    if not target_info then
      return M.invalid_reply()
    end
    local target_name = target_info["name"]
    local target_name_on_disk = target_info["nameOnDisk"]
    if target_name:find("_autogen") == nil then
      local target_type = target_info["type"]:lower():gsub("_", " ")
      local display_name = target_name .. " (" .. target_type .. ")"
      local paths_info = target_info.paths
      if type(paths_info) ~= "table" or type(paths_info.build) ~= "string" then
        return M.invalid_reply()
      end
      local path = paths_info.build
      if type(target_name_on_disk) == "string" then -- only executables have name on disk?
        path = path .. "/" .. target_name_on_disk
      end
      local abs_path = ""
      if target_type == "executable" then
        local artifacts = target_info.artifacts
        local artifact = type(artifacts) == "table" and artifacts[1]
        if type(artifact) ~= "table" or type(artifact.path) ~= "string" then
          return M.invalid_reply()
        end
        abs_path = M.resolve_path(config.build_directory, artifact.path).filename
      end
      if not (opt.only_executable and (target_type ~= "executable")) then
        if target_name == config.build_target then
          table.insert(targets, 1, target_name)
          table.insert(display_targets, 1, display_name)
          table.insert(paths, 1, path)
          table.insert(abs_paths, 1, abs_path)
        else
          table.insert(targets, target_name)
          table.insert(display_targets, display_name)
          table.insert(paths, path)
          table.insert(abs_paths, abs_path)
        end
      end
      if opt.query_sources then -- get all source files related to this target
        local target_sources = target_info.sources
        if target_sources ~= nil and type(target_sources) ~= "table" then
          return M.invalid_reply()
        end
        for _, source in ipairs(target_sources or {}) do
          if type(source) ~= "table" or type(source.path) ~= "string" then
            return M.invalid_reply()
          end
          local source_abs_path = M.resolve_path(config.cwd, source.path).filename
          table.insert(sources, {
            path = source_abs_path,
            type = target_type,
            name = target_name,
            display_name = display_name,
          })
        end
      end
    end
  end

  if opt.query_sources then
    return Result:new(Types.SUCCESS, {
      targets = targets,
      display_targets = display_targets,
      paths = paths,
      abs_paths = abs_paths,
      sources = sources,
    }, "Success!")
  else
    return Result:new(
      Types.SUCCESS,
      { targets = targets, display_targets = display_targets, paths = paths, abs_paths = abs_paths },
      "Success!"
    )
  end
end

---@param config Config
---@return table<string,cmake.Target>
---@return cmake.Result? error
function M.info(config)
  local codemodel_targets = config:get_codemodel_targets()
  if codemodel_targets.code ~= Types.SUCCESS then
    return {}, codemodel_targets
  end

  local result = {}

  local references = codemodel_targets.data
  ---@cast references cmake.TargetReference[]
  for _, target in ipairs(references) do
    local target_info = config:get_code_model_target_info(target)
    if not target_info then
      return {}, M.invalid_reply()
    end
    local name = target_info["name"]
    result[name] = target_info
  end
  return result
end

return M
