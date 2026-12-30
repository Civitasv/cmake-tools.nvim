local osys = require("cmake-tools.osys")

---@class BuildPreset: CMakeBuildPreset
---@field valid boolean
local BuildPreset = {}

---@param cwd string
---@param obj CMakeBuildPreset?
---@return BuildPreset
function BuildPreset:new(cwd, obj)
  local instance = setmetatable(obj or {}, { __index = self })
  instance.__index = self
  instance.environment = instance.environment or {}
  instance.cwd = cwd

  if instance.valid == nil then
    instance.valid = true
  end

  ---@cast instance BuildPreset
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
    local names = self.targets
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
