local osys = require("cmake-tools.osys")
local log = require("cmake-tools.log")
local utils = require("cmake-tools.utils")
local shell = require("cmake-tools.shell")

---@class terminal : cmake.Backend
local _terminal = {
  id = nil, -- id for the unified terminal
  id_old = nil, -- Old id to keep track of the buffer
}

local active

---@param bufnr integer?
local function delete_terminal_buffer(bufnr)
  if not bufnr then
    return
  end
  if _terminal.id == bufnr then
    _terminal.id = nil
  end
  if _terminal.id_old == bufnr then
    _terminal.id_old = nil
  end
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end
  local ok, chan = pcall(function()
    return vim.bo[bufnr].channel
  end)
  if ok and type(chan) == "number" and chan > 0 then
    pcall(vim.fn.jobstop, chan)
    -- Drain the PTY close event before wiping the buffer. With input still
    -- queued, deleting it first can leave Neovim looping in term_delayed_free.
    pcall(vim.fn.jobwait, { chan }, 1000)
  end
  pcall(vim.api.nvim_buf_delete, bufnr, { force = true })
end

---@param pid integer
---@param out integer[]
local function collect_descendants(pid, out)
  for _, child in ipairs(vim.api.nvim_get_proc_children(pid) or {}) do
    table.insert(out, child)
    collect_descendants(child, out)
  end
end

local last_run_config = {
  build_dir = nil,
  launch_cmd = nil,
}

function _terminal.has_active_job(opts)
  if _terminal.id then
    -- first, check if this buffer is valid
    if not vim.api.nvim_buf_is_valid(_terminal.id) then
      _terminal.id = nil
      return false
    end
    if active and active.buffer == _terminal.id and active.started_lock then
      if vim.fn.getfsize(active.lock_file) <= 0 then
        return false
      end
    end
    local main_pid = vim.api.nvim_buf_get_var(_terminal.id, "terminal_job_pid")
    local child_procs = vim.api.nvim_get_proc_children(main_pid)

    if next(child_procs) then
      return true
    end
  end

  return false
end

function _terminal.show(opts)
  if not _terminal.id or not vim.api.nvim_buf_is_valid(_terminal.id) then
    _terminal.id = nil
    log.info("There is no terminal instance")
    return
  end

  local win_id = _terminal.reposition(opts)

  if win_id ~= -1 then
    -- The window is alive, so we set buffer in window
    vim.api.nvim_win_set_buf(win_id, _terminal.id)
    if opts.auto_resize then
      if opts.split_direction == "horizontal" then
        vim.api.nvim_win_set_height(win_id, opts.split_size)
      else
        vim.api.nvim_win_set_width(win_id, opts.split_size)
      end
    end
  elseif win_id >= -1 then
    -- The window is not active, we need to create a new buffer
    vim.cmd(":" .. opts.split_direction .. " " .. opts.split_size .. "sp") -- Split
    vim.api.nvim_win_set_buf(0, _terminal.id)
  else
    -- log.error("Invalid window Id!")
    -- do nothing
  end
end

-- Make a new terminal named term_name
function _terminal.new_instance(term_name, opts, initial_command)
  local buffers_before = vim.api.nvim_list_bufs()

  -- Now create the plit
  if initial_command then
    vim.cmd(":" .. opts.split_direction .. " " .. opts.split_size .. "new")
    local channel
    if vim.fn.has("nvim-0.11") == 1 then
      channel = vim.fn.jobstart(initial_command, { term = true })
    else
      channel = vim.fn.termopen(initial_command)
    end
    assert(channel > 0, "Cannot start terminal command")
  else
    vim.cmd(":" .. opts.split_direction .. " " .. opts.split_size .. "sp | :term")
  end
  -- local new_name = vim.fn.fnamemodify(term_name, ":t")                           -- Extract only the terminal name and reassign it
  vim.api.nvim_buf_set_name(vim.api.nvim_get_current_buf(), term_name) -- Set the buffer name
  if opts.split_direction == "horizontal" then
    vim.wo.winfixheight = true
  else
    vim.wo.winfixwidth = true
  end
  vim.cmd(":setlocal laststatus=3") -- Let there be a single status/lualine in the neovim instance

  -- Renamming a terminal buffer creates a new hidden buffer, so duplicate terminals need to be deleted
  local new_buffers_list = vim.api.nvim_list_bufs()
  local diff_buffers_list = _terminal.symmetric_difference(buffers_before, new_buffers_list)
  _terminal.delete_duplicate_terminal_buffers_except(term_name, diff_buffers_list)

  -- This is mainly for users to do filtering if necessary, as termial does not have a default type.
  -- Example: using a filter in 'hardtime.nvim' to make sure
  -- we can use chained hjkl keys in sucession in the terminal to scroll.
  -- It also makes it easier to get the terminals that are unique to cmake_tools
  vim.bo.filetype = "cmake_tools_terminal"

  _terminal.delete_scratch_buffers()

  local new_buffer_idx = _terminal.get_buffer_number_from_name(term_name)
  return assert(new_buffer_idx, "CMake terminal buffer was not created")
end

function _terminal.symmetric_difference(list1, list2)
  local unique_numbers = {}

  local list1_set = {}
  local list2_set = {}

  -- Create a set from list1
  for _, number in ipairs(list1) do
    list1_set[number] = true
  end

  -- Create a set from list2 and add numbers to unique_numbers if not in list1
  for _, number in ipairs(list2) do
    if not list1_set[number] then
      table.insert(unique_numbers, number)
    end
    list2_set[number] = true
  end

  -- Add numbers from list1 that are not in list2 to unique_numbers
  for _, number in ipairs(list1) do
    if not list2_set[number] then
      table.insert(unique_numbers, number)
    end
  end
  return unique_numbers
end

function _terminal.delete_duplicate_terminal_buffers_except(buffer_name, buffer_list)
  for _, buffer in ipairs(buffer_list) do
    local name = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buffer), ":t")
    -- if string.match(name, buffer_name) == name then
    if name == buffer_name then
      -- print('DONOT Delete: name in delete duplicate: ' .. name .. ', bufnr: ' .. buffer)
    else
      vim.cmd(":bw! " .. buffer)
    end
  end
end

function _terminal.delete_scratch_buffers()
  local buffers = vim.api.nvim_list_bufs()
  for _, buffer in ipairs(buffers) do
    local name = vim.api.nvim_buf_get_name(buffer)
    if string.match(name, "^scratch_") then
      vim.api.nvim_buf_delete(buffer, { force = true })
    end
  end
end

function _terminal.get_buffer_number_from_name(buffer_name)
  local buffers = vim.api.nvim_list_bufs()
  for _, bufnr in ipairs(buffers) do
    local name = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(bufnr), ":t")
    -- print('get_buffer_number_from_name: ' .. name .. ", required name: " .. buffer_name)
    if name == buffer_name then
      -- print(' HIT! get_buffer_number_from_name: ' .. name .. ", required name: " .. buffer_name)
      return bufnr
    end
  end
  return nil -- Buffer with the given name not found
end

function _terminal.send_data_to_terminal(buffer_idx, cmd, opts)
  if cmd ~= nil then
    if not opts or not opts.do_not_add_newline then
      if osys.iswin32 then
        cmd = cmd .. " \r\n"
      elseif osys.ismac then
        cmd = cmd .. " \n"
      elseif osys.islinux then
        cmd = cmd .. " \n"
      elseif osys.iswsl then
        --NOTE: Techinically, wsl-2 and linux are detected as linux. We might see a diferrence in wsl-1 vs wsl-2
        cmd = cmd .. " \n"
      end
    else
      -- Append a space but NOT the newline, so that the user has a chance to review the command before executing it
      cmd = cmd .. " "
    end
  end

  if opts and opts.win_id ~= -1 then
    -- The window is alive, so we set buffer in window
    vim.api.nvim_win_set_buf(opts.win_id, buffer_idx)
    if opts.auto_resize then
      if opts.split_direction == "horizontal" then
        vim.api.nvim_win_set_height(opts.win_id, opts.split_size)
      else
        vim.api.nvim_win_set_width(opts.win_id, opts.split_size)
      end
    end
  elseif opts and opts.win_id >= -1 then
    -- The window is not active, we need to create a new buffer
    vim.cmd(":" .. opts.split_direction .. " " .. opts.split_size .. "sp") -- Split
    vim.api.nvim_win_set_buf(0, buffer_idx) -- Set buffer to newly created window
  else
    -- log.error("Invalid window Id!")
    -- do nothing
  end

  -- Now, the cmake buffer's window is currently in focus

  if opts and opts.focus then
    -- We want to focus on the newly set terminal
    vim.api.nvim_set_current_win(opts.win_id)
    if opts.start_insert then
      vim.cmd("startinsert")
    end
  else
    -- We want to focus on our currently focused window and not ther cmake terminal
    local name = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(0))
    local basename = vim.fn.fnamemodify(name, ":t")
    if opts and (basename:sub(1, #opts.prefix) == opts.prefix) then -- If currently focused buffer is cmake buffer then ...
      -- Now we check again if the buffer needs to be focused as the user might be scrolling
      -- a cmake buffer and execute a :CMakeCommand, so we do not want to move their
      -- cursor out of the cmake buffer, as it can be annoying
      if opts and not opts.focus then
        vim.cmd("wincmd p") -- Goes back to previous window: Equivalent to [[ CTRL-W p ]]
      end
    end
  end

  -- Focus on the last line in the buffer to keep the scrolling output
  -- [[ We keep this option enabled by default because when users scroll the buffer and run :CMakeCommands,
  --    we must scroll the buffer even if they are focused on it
  -- ]]
  vim.api.nvim_buf_call(buffer_idx, function()
    local type = vim.api.nvim_get_option_value("buftype", {
      buf = buffer_idx,
    })
    if type == "terminal" then
      vim.cmd("normal! G")
    end
  end)

  -- Finally send data to the terminal for execution
  if cmd ~= nil then
    local chan = vim.api.nvim_buf_get_var(buffer_idx, "terminal_job_id")
    vim.api.nvim_chan_send(chan, cmd)
  end
end

function _terminal.create_if_not_exists(term_name, opts)
  local term_idx = nil
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    local name = vim.api.nvim_buf_get_name(bufnr)
    name = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(bufnr), ":t")
    if name == term_name then
      term_idx = bufnr
    else
    end
  end

  local terminal_already_exists = false

  if term_idx ~= nil and vim.api.nvim_buf_is_valid(term_idx) then
    local type = vim.api.nvim_get_option_value("buftype", {
      buf = term_idx,
    })
    if type == "terminal" then
      terminal_already_exists = true
    else
      delete_terminal_buffer(term_idx)
    end
  end

  if not terminal_already_exists then
    term_idx = _terminal.new_instance(term_name, opts)
    -- does_terminal_already_exist terminal will be default (false)
  end
  return terminal_already_exists, assert(term_idx)
end

function _terminal.reposition(opts)
  local all_open_cmake_terminal_buffers = _terminal.get_buffers_with_prefix(opts.prefix_name)
  -- Check all cmake terminals with buffers

  -- Check how, where and weather the buffers are displayed in the neovim instance
  local all_buffer_display_info = {}
  for _, buffer in ipairs(all_open_cmake_terminal_buffers) do
    table.insert(
      all_buffer_display_info,
      _terminal.get_buffer_display_info(buffer, {
        ignore_current_tab = false, -- Set this to true to get info of all tabs execept current tab
        get_unindexed_list = false, -- Set this to true for viewing a visually appealing nice table
      })
    )
  end

  local single_terminal_per_instance = opts.single_terminal_per_instance
  local single_terminal_per_tab = opts.single_terminal_per_tab
  local static_window_location = opts.keep_terminal_static_location

  local final_win_id = -1 -- If -1, then a new window needs to be created, otherwise, we must return an existing winid
  if single_terminal_per_instance then
    if static_window_location then
      _terminal.close_window_from_tabs_with_prefix(true, opts) -- Close all cmake windows in all other tabs
      local buflist = _terminal.check_if_cmake_buffers_are_displayed_across_all_tabs(opts) -- Get list of all buffers that are displayed in current tab
      if next(buflist) then
        for i = 1, #buflist do -- Buffers exist in current tab, so close all except first buffer in buflist
          if i > 1 then
            vim.api.nvim_win_close(buflist[i], false)
          end
        end
        final_win_id = buflist[1]
      end
    else
      _terminal.close_window_from_tabs_with_prefix(true, opts) -- Close all cmake windows in all tabs
      local buflist = _terminal.check_if_cmake_buffers_are_displayed_across_all_tabs(opts) -- Get list of all buffers that are displayed in current tab
      if next(buflist) then
        -- Buffers exist in current tab, so close all buffers in buflist
        for i = 1, #buflist do
          if i > 1 then
            vim.api.nvim_win_close(buflist[i], false)
          end
        end
      end
      final_win_id = -1
    end
  elseif single_terminal_per_tab then
    if static_window_location then
      local buflist = _terminal.check_cmake_buffers_are_displayed_in_current_tab(opts)
      if next(buflist) then
        for i = 1, #buflist do -- Buffers exist in current tab, so close all except first buffer in buflist
          if i > 1 then
            vim.api.nvim_win_close(buflist[i], false)
          end
        end
        final_win_id = buflist[1]
      else
        final_win_id = -1
      end
    else
      local buflist = _terminal.check_cmake_buffers_are_displayed_in_current_tab(opts)
      if next(buflist) then
        for i = 1, #buflist do -- Buffers exist in current tab, so close all except first buffer in buflist
          vim.api.nvim_win_close(buflist[i], false)
        end
      end
    end
  else
    -- Launch multiple terminals
    final_win_id = 0
    log.warn("Caution: Multiple termianls may clutter your workspace!")
  end

  return final_win_id
end

-- Matches all the tabs and wins with buffer_idx and retunrs list of winid's indexed with resprect to their tabpages
-- Set opts.get_unindexed_list = true for getting an iterable list of values that you can use to close windows with. These are returned as a for the current buffer.
-- Only set opts.get_unindexed_list to false for viewing buffer info... i.e. how they are laid out across tabs and windows
-- Set opts.ignore_current_tab to true if you want a list of windows only from other tabs.
function _terminal.get_buffer_display_info(buffer_idx, opts)
  local buffer_display_info = {}

  if opts and opts.get_unindexed_list then
    buffer_display_info = {}
  else
    buffer_display_info = { buffer_idx = buffer_idx, windows = {} }
  end

  for _, tabpage in ipairs(vim.api.nvim_list_tabpages()) do
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tabpage)) do
      if vim.api.nvim_win_get_buf(win) == buffer_idx then
        --
        -- This may seem a little hairy, but it has only 2 options
        --
        if opts and opts.get_unindexed_list then
          if opts.ignore_current_tab then
            if vim.api.nvim_get_current_tabpage() == tabpage then
              -- Ignore current tabpage if set: do nothing
            else
              table.insert(buffer_display_info, win)
            end
          else
            table.insert(buffer_display_info, win)
          end
        else
          if opts.ignore_current_tab then
            local tabpage_id = vim.api.nvim_tabpage_get_number(tabpage)
            if opts.ignore_current_tab and vim.api.nvim_get_current_tabpage() == tabpage then
              -- Ignore current tabpage if set: do nothing
            else
              table.insert(buffer_display_info.windows, { tabpage_id = tabpage_id, win = win })
            end
          else
            local tabpage_id = vim.api.nvim_tabpage_get_number(tabpage)
            if opts.ignore_current_tab and vim.api.nvim_get_current_tabpage() == tabpage then
              -- Ignore current tabpage if set: do nothing
            else
              table.insert(buffer_display_info.windows, { tabpage_id = tabpage_id, win = win })
            end
          end
        end
        --
        --
        --
      end
    end
  end

  return buffer_display_info
end

-- Close all window in all tabs by prefix.
-- @param ignore_current_tab: if ignore current tab
-- @param opts: { prefix_name }
function _terminal.close_window_from_tabs_with_prefix(ignore_current_tab, opts)
  local buffers = _terminal.get_buffers_with_prefix(opts.prefix_name)
  local unindexed_window_list = {}
  for _, buffer in ipairs(buffers) do
    local windows_open_for_buffer = _terminal.get_buffer_display_info(buffer, {
      ignore_current_tab = ignore_current_tab,
      get_unindexed_list = true,
    })
    for _, win in ipairs(windows_open_for_buffer) do
      table.insert(unindexed_window_list, win)
    end
  end
  for i = 1, #unindexed_window_list do
    if i > 1 then
      vim.api.nvim_win_close(unindexed_window_list[i], false)
    end
  end
end

function _terminal.check_cmake_buffers_are_displayed_in_current_tab(opts)
  local all_open_cmake_terminal_buffers = _terminal.get_buffers_with_prefix(opts.prefix_name)

  local current_tabpage = vim.api.nvim_get_current_tabpage()
  local current_windows = vim.api.nvim_tabpage_list_wins(current_tabpage)
  local displayed_windows = {}

  for _, win in ipairs(current_windows) do
    local win_bufnr = vim.api.nvim_win_get_buf(win)
    if vim.tbl_contains(all_open_cmake_terminal_buffers, win_bufnr) then
      table.insert(displayed_windows, win)
    end
  end

  return displayed_windows
end

function _terminal.check_if_cmake_buffers_are_displayed_across_all_tabs(opts)
  local all_open_cmake_terminal_buffers = _terminal.get_buffers_with_prefix(opts.prefix_name)
  local unindexed_window_list = {}
  for _, buffer in ipairs(all_open_cmake_terminal_buffers) do
    local windows_open_for_buffer = _terminal.get_buffer_display_info(buffer, {
      ignore_current_tab = false,
      get_unindexed_list = true,
    })
    for _, win in ipairs(windows_open_for_buffer) do
      table.insert(unindexed_window_list, win)
    end
  end
  -- Now, we return the list of buffers
  return unindexed_window_list
end

function _terminal.get_windows_in_other_tabs(buflist, opts)
  local current_tabpage = vim.api.nvim_get_current_tabpage()
  local windows = {}

  for _, tabpage in ipairs(vim.api.nvim_list_tabpages()) do
    if not opts.ignore_current_tab or tabpage ~= current_tabpage then
      for _, win in ipairs(vim.api.nvim_tabpage_list_wins(tabpage)) do
        local bufnr = vim.api.nvim_win_get_buf(win)
        if vim.tbl_contains(buflist, bufnr) then
          table.insert(windows, win)
        end
      end
    end
  end

  return windows
end

function _terminal.get_buffers_with_prefix(prefix)
  local buffers = vim.api.nvim_list_bufs()
  local filtered_buffers = {}

  for _, buffer in ipairs(buffers) do
    local name = vim.api.nvim_buf_get_name(buffer)
    local basename = vim.fn.fnamemodify(name, ":t")
    if basename:sub(1, #prefix) == prefix then
      table.insert(filtered_buffers, buffer)
    end
  end

  return filtered_buffers
end

-- Use Neovim's private temporary directory, removed at editor exit.
local tmp_dir = vim.fn.tempname()
local get_tmp_dir = function()
  return tmp_dir
end

---@param file_name string name of the file
---@return string
local get_tmp_file_path = function(file_name)
  return get_tmp_dir() .. "/" .. file_name
end

---@param file_name string
local create_tmp_file = function(file_name)
  vim.fn.mkdir(get_tmp_dir(), "p")
  local tmp_file = assert(io.open(get_tmp_file_path(file_name), "w"))
  tmp_file:close()
end

---@return string
local get_lock_file_path = function()
  return get_tmp_file_path(".lock")
end

---@return string
local get_pending_file_path = function()
  return get_tmp_file_path(".pending")
end

---@return string
local get_last_exit_code_file_path = function()
  return get_tmp_file_path("exit_code")
end

local create_lock_file = function()
  create_tmp_file(".lock")
end

local is_fish_shell = shell.is_fish_shell
local is_cmd = shell.is_cmd
local is_power_shell = shell.is_power_shell
local is_pwsh = shell.is_pwsh
local is_windows_shell = shell.is_windows_shell

---@param value string
---@return string
local function posix_shell_quote(value)
  return "'" .. value:gsub("'", "'\\''") .. "'"
end

---@return boolean
local function use_posix_subshell()
  return not is_fish_shell() and not (osys.iswin32 and is_windows_shell())
end

---@param body string
---@return string
local function wrap_posix_command(body)
  local dir = get_tmp_dir()
  if osys.iswin32 then
    dir = dir:gsub("\\", "/")
  end
  return "(__d="
    .. posix_shell_quote(dir)
    .. ';__f(){ trap "" INT;echo $1 >"$__d/exit_code"&&\\rm -f "$__d/.lock";};'
    .. "trap '__f $?' EXIT;trap '__f 130;trap - EXIT;exit 130' INT;"
    .. 'echo 1 >"$__d/.lock";'
    .. body
    .. ")"
end

---creates command that handles all of our post command stuff for on_exit handling
---@return string
local get_command_handling_on_exit = function()
  local exit_code_file_path = get_last_exit_code_file_path()
  local lock_file_path = get_lock_file_path()

  if osys.iswin32 then
    if is_power_shell() or is_pwsh() then
      exit_code_file_path = exit_code_file_path:gsub("/", "\\"):gsub("'", "''")
      lock_file_path = lock_file_path:gsub("/", "\\"):gsub("'", "''")
      return "`$ec = `$LASTEXITCODE; Set-Content -Path '"
        .. exit_code_file_path
        .. "' -Value `$ec; Remove-Item '"
        .. lock_file_path
        .. "'"
    elseif is_cmd() then
      exit_code_file_path = exit_code_file_path:gsub("/", "\\")
      lock_file_path = lock_file_path:gsub("/", "\\")
      return 'echo !errorlevel! > "'
        .. exit_code_file_path
        .. '" & del /Q "'
        .. lock_file_path
        .. '"'
    else
      -- bash-like on windows
      exit_code_file_path = exit_code_file_path:gsub("\\", "/")
      lock_file_path = lock_file_path:gsub("\\", "/")
    end
  end

  local exit_op = "$?"
  local escape_rm = " \\rm -f "
  local and_op = " &&"
  if is_fish_shell() then
    exit_op = "$status"
    escape_rm = " command rm -f "
  end

  return "echo "
    .. exit_op
    .. " > "
    .. vim.fn.shellescape(exit_code_file_path)
    .. and_op
    .. escape_rm
    .. vim.fn.shellescape(lock_file_path)
end

---tries to read the number stored in exit_code_file_path
---@param exit_code_file_path? string
---@return number|nil
local get_last_exit_code = function(exit_code_file_path)
  local file = io.open(exit_code_file_path or get_last_exit_code_file_path(), "r")
  if not file then
    log.warn("Could not find last tmp file containing exit code")
    return nil
  end
  local code = tonumber(file:read("*n"))
  file:close()
  return code
end

---
---@param cmd string command that will be run in the terminal
---@param env_script string
---@param env cmake.Environment
---@param args string[]
---@param cwd string
---@param opts cmake.TerminalOptions
---@param on_exit cmake.OnExit
---@param on_output cmake.OnOutput
function _terminal.run(cmd, env_script, env, args, cwd, opts, on_exit, on_output)
  local function prepare_run(cmd, env, args, cwd)
    -- Escape all special pattern characters
    local escapedCwd = cwd:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
    cmd = cmd:gsub(escapedCwd, (osys.iswin32 and is_windows_shell()) and ".\\" or "./")
    if osys.iswin32 then
      if is_cmd() then
        cwd = cwd:gsub("/", "\\")
      elseif not is_windows_shell() then
        cwd = cwd:gsub("\\", "/")
      end
    end
    local literal_shell = not opts.use_shell_alias and not (osys.iswin32 and is_windows_shell())
    local quote = literal_shell and vim.fn.shellescape or utils.shell_quote
    cwd = quote(cwd)
    if not opts.use_shell_alias then
      cmd = quote(cmd)
    end
    local envTbl = {}
    for k, v in pairs(env) do
      if literal_shell then
        assert(k:match("^[%a_][%w_]*$"), "Invalid environment variable name: " .. k)
        table.insert(envTbl, k .. "=" .. quote(tostring(v)))
      elseif osys.iswin32 and is_cmd() then
        table.insert(envTbl, 'set "' .. k .. "=" .. tostring(v) .. '" &&')
      else
        local fmtStr = osys.iswin32 and "set %s=%s" or "%s=%s"
        table.insert(envTbl, string.format(fmtStr, k, v))
      end
    end
    env = table.concat(envTbl, " ")
    args = table.concat(vim.tbl_map(quote, args), " ")

    return cmd, env, args, cwd
  end

  -- prefix is added to the terminal name because the reposition_term() function needs to find it
  local terminal_already_exists, buffer_idx = _terminal.create_if_not_exists(
    opts.prefix_name .. opts.name, -- [CMakeTools]Executor Terminal/Runner Terminal
    opts
  )
  _terminal.id = buffer_idx

  -- Reposition the terminal buffer, before sending commands
  local final_win_id = _terminal.reposition(opts)

  local final_cmd, final_env, final_args, build_dir = prepare_run(cmd, env, args, cwd)
  local full_cmd
  local call_update

  local termOpts = {
    win_id = final_win_id,
    prefix = opts.prefix_name,
    split_direction = opts.split_direction,
    split_size = opts.split_size,
    start_insert = opts.start_insert,
    auto_resize = opts.auto_resize,
    focus = opts.focus,
  }

  local windows_wrapper = osys.iswin32 and is_windows_shell()
  if not opts.use_shell_alias then
    local shell_prefix, cd_sep, shell_suffix, chain_symb = "", " && ", "", "; "
    local windows_start = ""
    if windows_wrapper then
      local pending_path = get_pending_file_path():gsub("/", "\\")
      if is_pwsh() or is_power_shell() then
        shell_prefix = vim.o.shell .. ' -Command "'
        cd_sep = is_pwsh() and " && " or "; " -- 5.1 vs pwsh 7+
        windows_start = "Remove-Item -ErrorAction SilentlyContinue '"
          .. pending_path:gsub("'", "''")
          .. "'; "
      else
        shell_prefix = 'cmd /D /V:ON /S /C "'
        cd_sep = " && "
        chain_symb = " & "
        windows_start = 'del /Q "' .. pending_path .. '" & '
      end
      shell_suffix = '"'
    end

    local env_script_part = ""
    if env_script and env_script:match("^%s*$") == nil then
      local cleaned = env_script:gsub("%s*$", "")
      env_script_part = cleaned .. cd_sep
    end

    local body = (osys.iswin32 and is_cmd() and "cd /d " or "cd ")
      .. build_dir
      .. cd_sep
      .. env_script_part
      .. (final_env .. (final_env ~= "" and " " or ""))
      .. final_cmd
      .. ((final_args ~= "" and " " or "") .. final_args)

    if use_posix_subshell() then
      full_cmd = wrap_posix_command(body)
    else
      local exit_handler = chain_symb .. get_command_handling_on_exit()
      full_cmd = shell_prefix .. windows_start .. body .. exit_handler .. shell_suffix
    end
  else
    if windows_wrapper then
      error("using a shell alias is currently not suported for windows")
    end

    local exit_handler = "; " .. get_command_handling_on_exit()
    local alias_name = "cmake_run_target"
    local update_function = "cmake_update_target"

    full_cmd = (final_env ~= "" and (final_env .. " ") or "") .. alias_name .. " " .. final_args
    if not is_fish_shell() and (osys.islinux or osys.iswsl or osys.ismac) then
      -- adding a space in front of the command prevents bash from recording the command in the history (if configured)
      full_cmd = " " .. full_cmd
    end

    call_update = string.format(" %s '%s' '%s'", update_function, build_dir, final_cmd)

    --- NOTE: env_script needs to be run only once if the terminal buffer does not already exist
    --- We compare the old and the new id and only if they are not the same, plus if the terminal exists,
    --    only then, we do not reinitialize the environment, else we reinit the env
    if not terminal_already_exists or _terminal.id_old ~= _terminal.id then
      local env_var_build = "CMAKE_TOOLS_BUILD_DIR"
      local env_var_target = "CMAKE_TOOLS_LAUNCH_TARGET"

      local userEnvScript = env_script
      local fmt = {}

      if is_fish_shell() then
        fmt.update_func = "function %s; set -g %s $argv[1]; set -g %s $argv[2]; end; "
        fmt.run_func = string.format(
          "function %s; cd $%s && eval '$%s $argv' %s; end; ",
          alias_name,
          env_var_build,
          env_var_target,
          exit_handler
        )
      else
        fmt.update_func = "%s() { export %s=$1; export %s=$2; }; "
        local run_body = wrap_posix_command(
          string.format("cd $%s && eval '$%s $*'", env_var_build, env_var_target)
        )
        fmt.run_func = string.format("%s() { %s; }; ", alias_name, run_body)
      end

      -- Depending how the user defined env_script ends, we have to strip a trailing
      -- semicolon and replace it by a && to only clear the console if the user defined
      -- env_script ran successfully
      if userEnvScript and userEnvScript:match("^%s*$") == nil then
        if userEnvScript:match(";%s*$") then
          userEnvScript = userEnvScript:match("^(.-);%s*$") .. "&&"
        elseif not userEnvScript:match("&&%s*$") then
          userEnvScript = userEnvScript .. "&&"
        end
      end

      env_script = string.format(fmt.update_func, update_function, env_var_build, env_var_target)
        .. call_update
        .. " && "
        .. fmt.run_func
        .. userEnvScript
        .. "clear"

      if not is_fish_shell() and (osys.islinux or osys.iswsl or osys.ismac) then
        -- adding a space in front of the command prevents bash from recording the command in the history (if configured)
        env_script = " " .. env_script
      end

      _terminal.id_old = _terminal.id
      _terminal.send_data_to_terminal(buffer_idx, env_script, termOpts)
    end
  end

  if
    opts.use_shell_alias
    and (last_run_config.build_dir ~= build_dir or last_run_config.launch_cmd ~= final_cmd)
  then
    if last_run_config.build_dir then
      _terminal.send_data_to_terminal(buffer_idx, call_update, termOpts)
    end

    last_run_config.build_dir = build_dir
    last_run_config.launch_cmd = final_cmd
  end

  termOpts.do_not_add_newline = opts.do_not_add_newline

  -- A freshly created Windows ConPTY shell may not accept input until the
  -- initial prompt has been rendered. Bound the wait for custom prompts.
  if osys.iswin32 and is_cmd() and not terminal_already_exists then
    vim.wait(1500, function()
      if not vim.api.nvim_buf_is_valid(buffer_idx) then
        return true
      end
      for _, line in ipairs(vim.api.nvim_buf_get_lines(buffer_idx, 0, -1, false)) do
        if line:match(">%s*$") then
          return true
        end
      end
      return false
    end, 20)
  end

  local exit_code_file = get_last_exit_code_file_path()
  local lock_file = get_lock_file_path()
  local pending_file = windows_wrapper and get_pending_file_path() or nil
  vim.fn.delete(exit_code_file)
  create_lock_file()
  if pending_file then
    create_tmp_file(".pending")
  end

  -- Normally reuse the interactive shell. If CMD's input stream is already
  -- closed, no bytes were accepted: start the command with the replacement
  -- terminal instead. Never retry a command whose input was accepted.
  local sent, send_error = pcall(_terminal.send_data_to_terminal, buffer_idx, full_cmd, termOpts)
  local script
  if not sent then
    if
      osys.iswin32
      and is_cmd()
      and not opts.do_not_add_newline
      and tostring(send_error):find("Can't send data to closed stream", 1, true)
    then
      script = get_tmp_file_path("command.cmd"):gsub("/", "\\")
      local file = assert(io.open(script, "w"))
      file:write(full_cmd .. "\n")
      file:close()
      delete_terminal_buffer(buffer_idx)
      buffer_idx = _terminal.new_instance(
        opts.prefix_name .. opts.name,
        opts,
        { vim.o.shell, "/D", "/V:OFF", "/K", script }
      )
      _terminal.id = buffer_idx
      termOpts.win_id = _terminal.reposition(opts)
      _terminal.send_data_to_terminal(buffer_idx, nil, termOpts)
    else
      vim.fn.delete(lock_file)
      if pending_file then
        vim.fn.delete(pending_file)
      end
      error(send_error, 0)
    end
  end

  local channel = vim.api.nvim_buf_get_var(buffer_idx, "terminal_job_id")
  local task = {
    buffer = buffer_idx,
    lock_file = lock_file,
    exit_code_file = exit_code_file,
    pending_file = pending_file,
    started_lock = use_posix_subshell(),
    windows_wrapper = windows_wrapper,
  }
  active = task
  local function finish(code)
    if active ~= task then
      return
    end
    active = nil
    if script then
      vim.fn.delete(script)
    end
    if task.pending_file then
      vim.fn.delete(task.pending_file)
    end
    if code then
      -- A cancelled command's shell trailer may still run. Its lock and
      -- alias must never refer to a subsequent command.
      vim.fn.delete(task.lock_file)
      tmp_dir = vim.fn.tempname()
      _terminal.id_old = nil
    else
      code = get_last_exit_code(task.exit_code_file)
    end
    if opts.close_on_exit and vim.api.nvim_buf_is_valid(buffer_idx) then
      _terminal.close(opts)
    end
    if on_exit then
      on_exit(code)
    end
  end
  task.stop = function()
    if task.stopping then
      return
    end
    task.stopping = true
    if vim.api.nvim_buf_is_valid(buffer_idx) then
      local pid = vim.b[buffer_idx].terminal_job_pid
      local children = {}
      if pid then
        collect_descendants(pid, children)
      end
      if #children == 0 then
        -- Discard the line even if the shell has not read it yet.
        delete_terminal_buffer(buffer_idx)
      else
        for _, child in ipairs(children) do
          pcall(vim.uv.kill, child, 9)
        end
      end
    end
    finish(130)
  end

  local function poll()
    if active ~= task or task.stopping then
      return
    end
    if not utils.file_exists(task.lock_file) then
      return finish()
    end
    if not vim.api.nvim_buf_is_valid(buffer_idx) or vim.fn.jobwait({ channel }, 0)[1] ~= -1 then
      return finish(1)
    end
    -- On Windows shells (cmd.exe / PowerShell), the entire command including
    -- its exit trailer runs inside one wrapper child process (`cmd /C` or
    -- `powershell -Command`). Once `.pending` is removed, the wrapper has
    -- started and remains alive until after `.lock` is deleted; if it exits
    -- with `.lock` still present, it was interrupted (e.g. Ctrl-C).
    if task.windows_wrapper and not utils.file_exists(task.pending_file) then
      if _terminal.has_active_job() then
        task.idle_since = nil
      else
        task.idle_since = task.idle_since or vim.uv.now()
        if vim.uv.now() - task.idle_since >= 250 then
          if not utils.file_exists(task.lock_file) then
            return finish()
          end
          return finish(130)
        end
      end
    end
    vim.defer_fn(poll, 25)
  end
  poll()
end

function _terminal.close(opts)
  if not _terminal.id or not vim.api.nvim_buf_is_valid(_terminal.id) then
    _terminal.id = nil
    log.info("There is no terminal instance")
    return
  end

  local win_id = _terminal.reposition(opts)

  if win_id ~= -1 then
    vim.api.nvim_win_close(win_id, false)
  else
    -- log.error("Invalid window Id!")
    -- do nothing
  end
end

function _terminal.stop()
  if active then
    active.stop()
  end
end

function _terminal.is_installed()
  return true
end

return _terminal
