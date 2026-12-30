-- Shared runner/executor dispatch; terminal completion is delivered once.
local Result = require("cmake-tools.result")
local Types = require("cmake-tools.types")

local M = {}

-- Adapters are singleton tables shared by executor and runner registries.
-- Track ownership by adapter identity, not its user-facing name or role.
local active = {}

---@param backend cmake.Backend
---@return boolean
function M.is_active(backend)
  return active[backend] ~= nil
end

---@param backend cmake.Backend
---@param role "runner"|"executor"
---@param opts cmake.BackendOptions
function M.stop(backend, role, opts)
  local owner = active[backend]
  if owner and owner.role ~= role then
    return
  end
  backend.stop(owner and owner.opts or opts)
end

local function close_notification(ntfy)
  if ntfy.close then
    ntfy:close()
  end
end

local notify_update_line = function(ntfy)
  return function(out, err)
    if not ntfy.enabled then
      return
    end
    local line = err and err or out
    -- only show lines containing build progress e.g [ 12%]
    if type(line) == "string" and line:match("^%[%s*%d+%s*%%%]") then
      ntfy:notify(line, err and "warn" or "info")
      ntfy:startSpinner()
    end
  end
end

---@class cmake.ProcessSpec
---@field role "runner"|"executor"
---@field cmd string
---@field env_script string
---@field env cmake.Environment
---@field args string[]
---@field cwd string
---@field backend cmake.BackendConfig

---Dispatch through the existing backend protocol.
---Keep notifications, scratch output and public Result semantics identical.
---@param spec cmake.ProcessSpec
---@param get_backend fun(name:string):cmake.Backend
---@param save_buffers fun()
---@param callback? fun(result: cmake.Result)
function M.dispatch(spec, get_backend, save_buffers, callback)
  local backend
  local owner = { role = spec.role, opts = spec.backend.opts }
  local notification = require("cmake-tools.notification")
  local scratch = require("cmake-tools.scratch")
  local ntfy = notification:new(spec.role)
  local resolved, value = pcall(get_backend, spec.backend.name)
  if not resolved or not value then
    local message = "Process failed to start: " .. tostring(resolved and spec.backend.name or value)
    ntfy:notify(message, "error")
    close_notification(ntfy)
    if type(callback) == "function" then
      callback(Result:new_error(Types.CMAKE_RUN_FAILED, message))
    end
    return
  end
  backend = value
  if M.is_active(backend) then
    local message = "Another CMake job already running on this backend"
    ntfy:notify(message, "error")
    close_notification(ntfy)
    if type(callback) == "function" then
      callback(Result:new_error(Types.ANOTHER_JOB_RUNNING, message))
    end
    return
  end

  ntfy:notify(spec.cmd, "info")

  local completed = false
  local on_output = notify_update_line(ntfy)
  local function finish(code, startup_error)
    if completed then
      return
    end
    completed = true
    if active[backend] == owner then
      active[backend] = nil
    end
    ntfy:stopSpinner()
    if startup_error or type(code) ~= "number" then
      local message = startup_error and ("Process failed to start: " .. tostring(startup_error))
        or "Process completed without a valid exit code"
      ntfy:notify(message, "error", { icon = "", timeout = 3000 })
      close_notification(ntfy)
      if type(callback) == "function" then
        callback(Result:new_error(Types.CMAKE_RUN_FAILED, message))
      end
      return
    end
    local msg = "Exited with code " .. code
    local icon = ""
    local level = nil
    if code ~= 0 then
      level = "error"
      icon = ""
    end
    ntfy:notify(msg, level, { icon = icon, timeout = 3000 })
    close_notification(ntfy)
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
  end

  active[backend] = owner
  local ok, err = pcall(function()
    save_buffers()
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
    backend.run(
      spec.cmd,
      spec.env_script,
      spec.env,
      spec.args,
      spec.cwd,
      spec.backend.opts,
      finish,
      function(out, output_error)
        if not completed then
          on_output(out, output_error)
        end
      end
    )
  end)
  if not ok then
    -- Preserve exceptions from a synchronous completion callback; they are
    -- not startup failures and must not cause a second result.
    if completed then
      error(err, 0)
    end
    finish(nil, err)
  end
end

return M
