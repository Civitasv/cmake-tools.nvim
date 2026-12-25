local osys = require("cmake-tools.osys")
local shell = require("cmake-tools.shell")

---@class vimux : executor, runner
local _vimux = {
  id = nil,
}

function _vimux.show(opts)
  vim.fn.VimuxInspectRunner()
end

function _vimux.close(opts)
  vim.fn.VimuxCloseRunner()
end

function _vimux.run(cmd, env_script, env, args, cwd, opts, on_exit, on_output)
  local full_cmd = _vimux.prepare_cmd_for_run(cmd, env, args, cwd)
  vim.fn.VimuxRunCommand(full_cmd)
  if type(on_exit) == "function" then
    on_exit(0) -- vimux does not provide exit codes, assume success
  end
end

function _vimux.has_active_job(opts)
  return false
end

function _vimux.stop(opts)
  vim.fn.VimuxSendKeys("C-c")
end

---Check if the executor is installed and can be used
---@return string|boolean
function _vimux.is_installed()
  if not vim.fn.exists(":VimuxRunCommand") then
    return "Vimux plugin is missing, please install it"
  end
  return true
end

function _vimux.prepare_cmd_for_run(cmd, env, args, cwd)
  local full_cmd = shell.build_shell_command(cmd, nil, env, args, cwd)

  if osys.iswin32 then -- wrap in sub process to prevent env vars from being persited
    full_cmd = 'cmd /C "' .. full_cmd .. '"'
  end

  return full_cmd
end

return _vimux
