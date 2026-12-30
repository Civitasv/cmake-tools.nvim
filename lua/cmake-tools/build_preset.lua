---@class BuildPreset: CMakeBuildPreset
---@field cwd string
---@field valid boolean
---@field environment table<string, string?>
local BuildPreset = {}

local INHERITABLE_SCALAR_FIELDS = {
  "configurePreset",
  "inheritConfigureEnvironment",
  "jobs",
  "configuration",
  "cleanFirst",
  "resolvePackageReferences",
  "verbose",
}

---@param target BuildPreset
---@param parent CMakeBuildPreset
local function merge_parent(target, parent)
  for _, field in ipairs(INHERITABLE_SCALAR_FIELDS) do
    if target[field] == nil and parent[field] ~= nil then
      target[field] = parent[field]
    end
  end

  if target.targets == nil and parent.targets ~= nil then
    target.targets = vim.deepcopy(parent.targets)
  end

  if target.nativeToolOptions == nil and parent.nativeToolOptions ~= nil then
    target.nativeToolOptions = vim.deepcopy(parent.nativeToolOptions)
  end

  if type(parent.environment) == "table" then
    for key, value in pairs(parent.environment) do
      if target.environment[key] == nil then
        target.environment[key] = value
      end
    end
  end
end

---@param target BuildPreset
---@param get_preset? fun(name: string): CMakeBuildPreset?
local function resolve_inheritance(target, get_preset)
  if type(get_preset) ~= "function" then
    return
  end

  ---@type table<string|CMakeBuildPreset, boolean>
  local visited = { [target] = true }
  if type(target.name) == "string" then
    visited[target.name] = true
  end

  ---@param node CMakeBuildPreset
  local function visit(node)
    local inherits = node.inherits
    ---@type string[]?
    local parent_names
    if type(inherits) == "string" then
      parent_names = { inherits }
    elseif type(inherits) == "table" then
      parent_names = inherits
    else
      return
    end

    for _, parent_name in ipairs(parent_names) do
      if type(parent_name) == "string" and not visited[parent_name] then
        local parent = get_preset(parent_name)
        if parent and not visited[parent] then
          visited[parent_name] = true
          visited[parent] = true
          merge_parent(target, parent)
          visit(parent)
        end
      end
    end
  end

  visit(target)
end

---@param cwd string
---@param obj CMakeBuildPreset?
---@param get_preset? fun(name: string): CMakeBuildPreset?
---@return BuildPreset
function BuildPreset:new(cwd, obj, get_preset)
  local instance = setmetatable(obj or {}, { __index = self })
  instance.__index = self
  instance.environment = instance.environment or {}
  instance.cwd = cwd

  if instance.valid == nil then
    instance.valid = true
  end

  ---@cast instance BuildPreset
  resolve_inheritance(instance, get_preset)
  return instance
end

---@return string[]|nil
function BuildPreset:get_build_target()
  if self.targets == nil then
    return nil
  end
  if type(self.targets) == "string" then
    return { self.targets }
  elseif type(self.targets) == "table" then
    local names = vim.deepcopy(self.targets)
    ---@cast names string[]
    return names
  end
  return nil
end

---@return string|nil
function BuildPreset:get_build_type()
  if self.configuration == nil then
    return nil
  end
  return self.configuration
end

---@return boolean
function BuildPreset:is_valid()
  return self.valid
end

return BuildPreset
