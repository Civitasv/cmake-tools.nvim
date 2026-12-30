---@class TestPreset: CMakeTestPreset
---@field cwd string
---@field valid boolean
---@field environment table<string, string?>
local TestPreset = {}
TestPreset.__index = TestPreset

local INHERITABLE_SCALAR_FIELDS = {
  "configurePreset",
  "inheritConfigureEnvironment",
  "configuration",
}

local INHERITABLE_OBJECT_FIELDS = {
  "output",
  "filter",
  "execution",
}

---@param target TestPreset
---@param parent CMakeTestPreset
local function merge_parent(target, parent)
  for _, field in ipairs(INHERITABLE_SCALAR_FIELDS) do
    if target[field] == nil and parent[field] ~= nil then
      target[field] = parent[field]
    end
  end

  if target.overwriteConfigurationFile == nil and parent.overwriteConfigurationFile ~= nil then
    target.overwriteConfigurationFile = vim.deepcopy(parent.overwriteConfigurationFile)
  end

  for _, field in ipairs(INHERITABLE_OBJECT_FIELDS) do
    if type(parent[field]) == "table" then
      if target[field] == nil then
        target[field] = vim.deepcopy(parent[field])
      elseif type(target[field]) == "table" then
        target[field] = vim.tbl_deep_extend("keep", target[field], parent[field])
      end
    end
  end

  if type(parent.environment) == "table" then
    for key, value in pairs(parent.environment) do
      if target.environment[key] == nil then
        target.environment[key] = value
      end
    end
  end
end

---@param target TestPreset
---@param get_preset? fun(name: string): CMakeTestPreset?
local function resolve_inheritance(target, get_preset)
  if type(get_preset) ~= "function" then
    return
  end

  ---@type table<string|CMakeTestPreset, boolean>
  local visited = { [target] = true }
  if type(target.name) == "string" then
    visited[target.name] = true
  end

  ---@param node CMakeTestPreset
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
---@param obj CMakeTestPreset?
---@param get_preset? fun(name: string): CMakeTestPreset?
---@return TestPreset
function TestPreset.new(cwd, obj, get_preset)
  local instance = setmetatable(obj or {}, TestPreset)
  instance.environment = instance.environment or {}
  instance.cwd = cwd

  if instance.valid == nil then
    instance.valid = true
  end

  ---@cast instance TestPreset
  resolve_inheritance(instance, get_preset)
  return instance
end

function TestPreset:isValid()
  return self.valid
end

return TestPreset
