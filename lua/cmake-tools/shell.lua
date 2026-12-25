local osys = require("cmake-tools.osys")
local utils = require("cmake-tools.utils")

local M = {}

function M.is_fish_shell()
  return string.find(vim.o.shell, "fish") ~= nil
end

function M.is_cmd()
  return string.find(vim.o.shell, "cmd") ~= nil
end

function M.is_power_shell()
  return string.find(vim.o.shell, "powershell") ~= nil
end

function M.is_pwsh()
  return string.find(vim.o.shell, "pwsh") ~= nil
end

function M.is_windows_shell()
  return M.is_pwsh() or M.is_cmd() or M.is_power_shell()
end

---@param cmd string
---@param env_script? string
---@param env? table<string, any>
---@param args? string[]
---@param cwd string
---@return string
function M.build_shell_command(cmd, env_script, env, args, cwd)
  local parts = { "cd", utils.shell_quote(cwd), "&&" }

  if env_script and env_script:match("^%s*$") == nil then
    local cleaned = env_script:gsub("%s*$", "")
    table.insert(parts, cleaned)
    table.insert(parts, "&&")
  end

  for k, v in pairs(env or {}) do
    if osys.iswin32 then
      table.insert(parts, "set " .. k .. "=" .. tostring(v) .. "&&")
    else
      table.insert(parts, k .. "=" .. utils.shell_quote(tostring(v)))
    end
  end

  table.insert(parts, utils.shell_quote(cmd))

  for _, arg in ipairs(args or {}) do
    table.insert(parts, utils.shell_quote(arg))
  end

  local full_cmd = table.concat(parts, " ")
  if osys.islinux or osys.iswsl or osys.ismac then
    -- Adding a leading space prevents shells from recording the command in history when configured.
    full_cmd = " " .. full_cmd
  end

  return full_cmd
end

return M
