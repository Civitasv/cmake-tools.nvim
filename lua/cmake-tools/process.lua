-- Shared runner/executor dispatch; backend lifecycle behavior is unchanged.
local Result = require("cmake-tools.result")
local Types = require("cmake-tools.types")

local M = {}

local notify_update_line = function(ntfy)
  return function(out, err)
    if not ntfy.enabled then
      return
    end
    local line = err and err or out
    if line ~= nil then
      if line and vim.fn.match(line, "^%[%s*(%d+)%s*%%%]") then -- only show lines containing build progress e.g [ 12%]
        ntfy:notify(line, err and "warn" or "info")
        ntfy:startSpinner()
      end
    end
  end
end

---@class cmake.ProcessSpec
---@field role "runner"|"executor"
---@field cmd string
---@field env_script string
---@field env table
---@field args string[]
---@field cwd string
---@field backend table

---Dispatch through the existing backend protocol.
---Keep notifications, scratch output and public Result semantics identical.
---@param spec cmake.ProcessSpec
---@param get_backend function
---@param save_buffers function
---@param callback? fun(result: cmake.Result)
function M.dispatch(spec, get_backend, save_buffers, callback)
  save_buffers()

  local notification = require("cmake-tools.notification")
  local scratch = require("cmake-tools.scratch")
  local ntfy = notification:new(spec.role)
  ntfy:notify(spec.cmd, "info")

  if scratch.buffer ~= nil then
    local label = spec.role == "runner" and "[RUN]:" or "[EXECUTE]:"
    local message = {
      label,
      spec.cmd,
      table.concat(spec.args, " "),
      "<ENV>",
      table.concat(spec.env, " "),
      "{CWD}",
      spec.cwd,
    }
    scratch.append(table.concat(message, " "))
  end

  get_backend(spec.backend.name).run(
    spec.cmd,
    spec.env_script,
    spec.env,
    spec.args,
    spec.cwd,
    spec.backend.opts,
    function(code)
      ntfy:stopSpinner()
      local msg = "Exited with code " .. code
      local icon = ""
      local level = nil
      if code ~= 0 then
        level = "error"
        icon = ""
      end
      ntfy:notify(msg, level, { icon = icon, timeout = 3000 })
      if type(callback) ~= "function" then
        return
      end
      if code == 0 then
        callback(Result:new(Types.SUCCESS, nil, nil))
      elseif spec.role == "runner" then
        callback(Result:new(Types.CMAKE_RUN_FAILED, nil, "Process exited with code " .. code))
      else
        callback(
          Result:new(
            Types.CMAKE_RUN_FAILED,
            nil,
            string.format(
              "Process %s %s (cwd=%s) exited with code %d",
              spec.cmd,
              table.concat(spec.args, " "),
              spec.cwd,
              code
            )
          )
        )
      end
    end,
    notify_update_line(ntfy)
  )
end

return M
