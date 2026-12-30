local log = require("cmake-tools.log")
local Job = require("cmake-tools.job")

---@class quickfix : cmake.Backend
local _quickfix = {
  job = nil,
}

---@param line string
---@return string
local function strip_ansi(line)
  -- Strip OSC sequences terminated by BEL or ST (e.g. compiler diagnostic hyperlinks)
  line = line:gsub("\27%][^\7\27]*\7", "")
  line = line:gsub("\27%][^\7\27]*\27\\", "")
  -- Strip CSI sequences (e.g. SGR colors, erase/cursor control)
  line = line:gsub("\27%[[0-9:;<=>?]*[ -/]*[@-~]", "")
  -- Strip charset selection sequences (e.g. ESC ( B)
  line = line:gsub("\27[%(%)%*%+][0-9A-Za-z]", "")
  -- Strip trailing carriage return
  line = line:gsub("\r$", "")
  return line
end

---@param encoding? string
---@param err? string
---@param data? string
---@return string?
local function normalize_line(encoding, err, data)
  local line = err ~= nil and err or data
  if line == nil then
    return nil
  end
  if type(line) ~= "string" then
    line = tostring(line)
  end
  if encoding and encoding ~= "" and encoding ~= "utf-8" then
    line = vim.fn.iconv(line, encoding, "utf-8")
  end
  return strip_ansi(line)
end

---@param efm? string|string[]
---@return string?
local function normalize_efm(efm)
  if type(efm) == "table" then
    efm = table.concat(efm, ",")
  end
  if type(efm) ~= "string" or efm == "" then
    return nil
  end
  return efm
end

---@param qf_id integer
---@return boolean
local function is_active_qf(qf_id)
  return qf_id > 0 and vim.fn.getqflist({ id = 0 }).id == qf_id
end

---@return boolean
local function is_at_qf_bottom()
  if vim.bo.buftype == "quickfix" then
    local current_buf = vim.api.nvim_win_get_buf(0)
    local cursor_pos = vim.api.nvim_win_get_cursor(0)
    local line_count = vim.api.nvim_buf_line_count(current_buf)
    return cursor_pos[1] >= line_count
  end
  return true
end

function _quickfix.scroll_to_bottom()
  vim.api.nvim_command("cbottom")
end

---@param qf_id integer
---@param encoding? string
---@param efm? string
---@param lines string[]
---@param err? string
---@param data? string
local function append_to_quickfix(qf_id, encoding, efm, lines, err, data)
  local line = normalize_line(encoding, err, data)
  if line == nil then
    return
  end

  table.insert(lines, line)
  local what = { id = qf_id, lines = { line } }
  if efm ~= nil then
    what.efm = efm
  end
  vim.fn.setqflist({}, "a", what)
  -- scroll the quickfix buffer to bottom
  if is_active_qf(qf_id) and _quickfix.check_scroll() then
    _quickfix.scroll_to_bottom()
  end
end

function _quickfix.show(opts)
  vim.api.nvim_command(opts.position .. " copen " .. opts.size)
  vim.api.nvim_command("wincmd p")
end

function _quickfix.close(opts)
  vim.api.nvim_command("cclose")
end

function _quickfix.run(cmd, env_script, env, args, cwd, opts, on_exit, on_output)
  local title = cmd .. " " .. table.concat(args, " ")
  vim.fn.setqflist({}, " ", { title = title })
  local qf_id = vim.fn.getqflist({ id = 0 }).id
  local efm = normalize_efm(opts.efm)
  ---@type string[]
  local lines = {}

  if opts.show == "always" then
    _quickfix.show(opts)
  end

  -- NOTE: Unused env_script for quickfix.run() as Job.start does not yet support running scripts

  _quickfix.job = Job.start({
    command = cmd,
    args = args,
    cwd = cwd,
    env = env,
    on_stdout = function(err, data)
      append_to_quickfix(qf_id, opts.encoding, efm, lines, err, data)
      if on_output ~= nil then
        on_output(data, err)
      end
    end,
    on_stderr = function(err, data)
      append_to_quickfix(qf_id, opts.encoding, efm, lines, err, data)
      if on_output ~= nil then
        on_output(data, err)
      end
    end,
    on_exit = function(_, code, signal)
      code = signal == 0 and code or 128 + signal
      local msg = "Exited with code " .. code
      table.insert(lines, msg)

      local was_active = is_active_qf(qf_id)
      local should_scroll = was_active and is_at_qf_bottom()
      local what = {
        id = qf_id,
        title = title,
        lines = lines,
      }
      if efm ~= nil then
        what.efm = efm
      end
      vim.fn.setqflist({}, "r", what)
      if should_scroll then
        _quickfix.scroll_to_bottom()
      end

      if code ~= 0 and opts.show == "only_on_error" then
        if was_active then
          _quickfix.show(opts)
          _quickfix.scroll_to_bottom()
        end
      end
      if code == 0 and opts.auto_close_when_success then
        if was_active then
          _quickfix.close(opts)
        end
      end
      if on_exit ~= nil then
        on_exit(code)
      end
    end,
  })
end

---Checks if there is an active job
---@param opts cmake.QuickfixOptions options for this adapter
---@return boolean
function _quickfix.has_active_job(opts)
  if not _quickfix.job or _quickfix.job.is_shutdown then
    return false
  end
  log.error(
    "A CMake task is already running: "
      .. _quickfix.job.command
      .. " Stop it before trying to run a new CMake task."
  )
  return true
end

---Stop the active job
---@param opts cmake.QuickfixOptions options for this adapter
---@return nil
function _quickfix.stop(opts)
  if not _quickfix.job or _quickfix.job.is_shutdown then
    return
  end
  _quickfix.job:stop()
end

function _quickfix.check_scroll()
  local function is_cursor_at_last_line()
    local current_buf = vim.api.nvim_win_get_buf(0)
    local cursor_pos = vim.api.nvim_win_get_cursor(0)
    local line_count = vim.api.nvim_buf_line_count(current_buf)

    return cursor_pos[1] == line_count - 1
  end

  local buffer_type = vim.bo.buftype

  if buffer_type == "quickfix" then
    return is_cursor_at_last_line()
  end

  return true
end

function _quickfix.is_installed()
  return true
end

return _quickfix
