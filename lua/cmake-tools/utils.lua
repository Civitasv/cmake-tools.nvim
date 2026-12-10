local Path = require("plenary.path")
local osys = require("cmake-tools.osys")
local Result = require("cmake-tools.result")
local Types = require("cmake-tools.types")
local notification = require("cmake-tools.notification")
local scratch = require("cmake-tools.scratch")
local log = require("cmake-tools.log")

---@alias executor_conf {name:string, opts:table}
---@alias runner_conf {name:string, opts:table}

local utils = {}

---Save all named, modified, normal buffers
function utils.save_all_named_buffers()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if
      vim.api.nvim_buf_is_loaded(buf)
      and vim.bo[buf].modified
      and vim.bo[buf].buftype == ""
      and vim.api.nvim_buf_get_name(buf) ~= ""
    then
      vim.api.nvim_buf_call(buf, function()
        vim.cmd("silent! write")
      end)
    end
  end
end

function utils.get_cmake_configuration(cwd)
  local cmakelists = Path:new(cwd, "CMakeLists.txt")
  if not cmakelists:is_file() then
    return Result:new(
      Types.CANNOT_FIND_CMAKE_CONFIGURATION_FILE,
      nil,
      "Cannot find CMakeLists.txt at cwd (" .. cwd .. ")."
    )
  end
  return Result:new(Types.SUCCESS, cmakelists, "cmake-tools has found CMakeLists.txt.")
end

-- Get string representation for object o
function utils.dump(o)
  if type(o) == "table" then
    local s = "{ "
    for k, v in pairs(o) do
      if type(k) ~= "number" then
        k = '"' .. k .. '"'
      end
      s = s .. "[" .. k .. "] = " .. utils.dump(v) .. ","
    end
    return s .. "} "
  else
    return tostring(o)
  end
end

function utils.get_path(str, sep)
  sep = sep or (osys.iswin32 and "\\" or "/")
  return str:match("(.*" .. sep .. ")")
end

function utils.mkdir(dir)
  local _dir = Path:new(dir)
  _dir:mkdir({ parents = true, exists_ok = true })
end

function utils.rmfile(file)
  if file:exists() then
    file:rm()
  end
end

function utils.file_exists(path)
  local file = Path:new(path)
  if not file:exists() then
    return false
  end
  return true
end

function utils.deepcopy(orig, copies)
  copies = copies or {}
  local orig_type = type(orig)
  local copy
  if orig_type == "table" then
    if copies[orig] then
      copy = copies[orig]
    else
      copy = {}
      copies[orig] = copy
      for orig_key, orig_value in next, orig, nil do
        copy[utils.deepcopy(orig_key, copies)] = utils.deepcopy(orig_value, copies)
      end
      setmetatable(copy, utils.deepcopy(getmetatable(orig), copies))
    end
  else -- number, string, boolean, etc
    copy = orig
  end
  return copy
end

---@param path string path of the file
---@return boolean success
local function create_parent_directory(path)
  local dir = vim.fn.fnamemodify(path, ":h")
  local ok, err = pcall(utils.mkdir, dir)
  if not ok then
    log.error("Cannot create directory " .. dir .. ": " .. tostring(err))
  end
  return ok
end

function utils.copyfile(src, target)
  if not utils.file_exists(src) then
    return
  end

  if not create_parent_directory(target) then
    return
  end

  local ok, err = vim.loop.fs_copyfile(src, target)
  if not ok then
    log.error("Cannot copy " .. src .. " to " .. target .. ": " .. tostring(err))
  end
end

function utils.softlink(src, target)
  if not utils.file_exists(src) then
    return
  end

  local stat = vim.loop.fs_lstat(target)
  if stat then
    if stat.type == "link" then
      if vim.loop.fs_readlink(target) == src then
        return
      end
    end
    local removed, err = os.remove(target)
    if not removed then
      log.error("Cannot replace " .. target .. ": " .. tostring(err))
      return
    end
  end

  if not create_parent_directory(target) then
    return
  end

  local ok, err = vim.loop.fs_symlink(src, target)
  if not ok then
    log.error("Cannot link " .. target .. " to " .. src .. ": " .. tostring(err))
  end
end

function utils.shell_quote(str)
  -- If the string already contains a double quote, assume the caller has handled quoting/escaping and leave it untouched
  if not string.find(str, '"') and string.find(str, " ") then
    return '"' .. str .. '"'
  else
    return str
  end
end

--- Get the appropriate executor by name
---@param name string
---@return executor
function utils.get_executor(name)
  return require("cmake-tools.executors")[name]
end

--- Get the appropriate runner by name
---@param name string
---@return runner
function utils.get_runner(name)
  return require("cmake-tools.runners")[name]
end

---@param executor_data executor_conf
function utils.show_executor(executor_data)
  utils.get_executor(executor_data.name).show(executor_data.opts)
end

---@param runner_data runner_conf
function utils.show_runner(runner_data)
  utils.get_runner(runner_data.name).show(runner_data.opts)
end

---@param executor_data executor_conf
function utils.close_executor(executor_data)
  utils.get_executor(executor_data.name).close(executor_data.opts)
end

---@param runner_data runner_conf
function utils.close_runner(runner_data)
  utils.get_runner(runner_data.name).close(runner_data.opts)
end

---@param executor_data executor_conf
function utils.stop_executor(executor_data)
  utils.get_executor(executor_data.name).stop(executor_data.opts)
end

---@param runner_data runner_conf
function utils.stop_runner(runner_data)
  utils.get_runner(runner_data.name).stop(runner_data.opts)
end

--- Check if exists active job.
---@param runner_data executor_conf the runner
---@param executor_data executor_conf the executor
-- @return true if exists else false
function utils.has_active_job(runner_data, executor_data)
  return utils.get_executor(executor_data.name).has_active_job(executor_data.opts)
  -- or utils.get_runner(runner_data.name).has_active_job(runner_data.opts)
end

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

---Apply wrap_call to a command, prepending the wrapper command and its arguments
---@param wrap_call string[]|nil table of wrapper command and its arguments
---@param cmd string the original command
---@param args table the original arguments
---@return string cmd the new command
---@return table args the new arguments
function utils.apply_wrap_call(wrap_call, cmd, args)
  if not wrap_call or #wrap_call == 0 then
    return cmd, args
  end
  local new_cmd = wrap_call[1]
  local new_args = {}
  for i = 2, #wrap_call do
    table.insert(new_args, wrap_call[i])
  end
  table.insert(new_args, cmd)
  vim.list_extend(new_args, args)
  return new_cmd, new_args
end

---Run a command using specified executor, this is used by generate, build, clean, install, etc.
---@param cmd string the executable to execute
---@param env_script string environment setup script
---@param env table environment variables
---@param args table arguments to the executable
---@param cwd string the directory to run in
---@param runner runner_conf the executor or runner
---@param callback nil|function extra arguments, f.e on_success is a callback to be called when the process finishes
---@return nil
function utils.run(cmd, env_script, env, args, cwd, runner, callback)
  -- save all
  utils.save_all_named_buffers()

  local ntfy = notification:new("runner")

  ntfy:notify(cmd, "info")

  if scratch.buffer ~= nil then
    local _mes =
      { "[RUN]:", cmd, table.concat(args, " "), "<ENV>", table.concat(env, " "), "{CWD}", cwd }
    scratch.append(table.concat(_mes, " "))
  end

  utils.get_runner(runner.name).run(cmd, env_script, env, args, cwd, runner.opts, function(code)
    ntfy:stopSpinner()
    local msg = "Exited with code " .. code
    local icon = ""
    local level = nil -- use the previously defined level
    if code ~= 0 then
      level = "error"
      icon = ""
    end
    ntfy:notify(msg, level, { icon = icon, timeout = 3000 })
    if type(callback) == "function" then
      if code == 0 then
        callback(Result:new(Types.SUCCESS, nil, nil))
      else
        callback(Result:new(Types.CMAKE_RUN_FAILED, nil, "Process exited with code " .. code))
      end
    end
  end, notify_update_line(ntfy))
end

---Run a command using specified executor, this is used by generate, build, clean, install, etc.
---@param cmd string the executable to execute
---@param env_script string environment setup script
---@param env table environment variables
---@param args table arguments to the executable
---@param cwd string the directory to run in
---@param executor executor_conf the executor or runner
---@param callback nil|fun(cmake.Result) extra arguments, f.e on_success is a callback to be called when the process exits with a 0 exit code
---@return nil
function utils.execute(cmd, env_script, env, args, cwd, executor, callback)
  -- save all
  utils.save_all_named_buffers()

  local ntfy = notification:new("executor")
  ntfy:notify(cmd, "info")

  if scratch.buffer ~= nil then
    local _mes =
      { "[EXECUTE]:", cmd, table.concat(args, " "), "<ENV>", table.concat(env, " "), "{CWD}", cwd }
    scratch.append(table.concat(_mes, " "))
  end

  utils
    .get_executor(executor.name)
    .run(cmd, env_script, env, args, cwd, executor.opts, function(code)
      ntfy:stopSpinner()
      local msg = "Exited with code " .. code
      local level = nil -- use the previously defined level
      local icon = ""
      if code ~= 0 then
        level = "error"
        icon = ""
      end
      ntfy:notify(msg, level, { icon = icon, timeout = 3000 })
      if type(callback) == "function" then
        if code == 0 then
          callback(Result:new(Types.SUCCESS, nil, nil))
        else
          callback(
            Result:new(
              Types.CMAKE_RUN_FAILED,
              nil,
              string.format(
                "Process %s %s (cwd=%s) exited with code %d",
                cmd,
                table.concat(args, " "),
                cwd,
                code
              )
            )
          )
        end
      end
    end, notify_update_line(ntfy))
end

function utils.get_nested(tbl, ...)
  local value = tbl
  for _, key in ipairs({ ... }) do
    value = value and value[key]
    if value == nil then
      return nil
    end
  end
  return value
end

function utils.split_string_by_delimiter(s, delimiter, item)
  local answer = {}
  local delimiter1 = delimiter or ";"
  for x in string.gmatch(s, "(.-)" .. delimiter1) do
    table.insert(answer, x)
  end
  if #answer == 0 then
    return nil
  elseif item then -- does the user want an entry verses a parsed table?
    if #answer >= item then
      return answer[item]
    else
      return nil
    end
  else
    return answer
  end
end

return utils
