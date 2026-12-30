---@alias cmake.ResultData Path|string|boolean|string[]|cmake.Kit[]|cmake.Target|cmake.TargetReference[]|cmake.TargetList|{path:string,isCMake?:boolean,isGenerated?:boolean}[]

---@class cmake.Result
---@field code number
---@field data? cmake.ResultData
---@field message string?
local Result = {
  code = 0,
  data = nil,
  message = "",
}

---@param code integer
---@param data? cmake.ResultData
---@param message? string
---@return cmake.Result
function Result:new(code, data, message)
  local obj = {}
  setmetatable(obj, { __index = self })

  obj.code = code
  obj.data = data
  obj.message = message
  return obj
end

---@param code integer
---@param message string
---@return cmake.Result
function Result:new_error(code, message)
  return self:new(code, nil, message)
end

---@return boolean
function Result:is_ok()
  return self.code == 0
end

return Result
