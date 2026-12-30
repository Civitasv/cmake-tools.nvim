local Path = require("cmake-tools.fs_path")
local osys = require("cmake-tools.osys")
local Result = require("cmake-tools.result")
local Types = require("cmake-tools.types")
local log = require("cmake-tools.log")

---@alias executor_conf cmake.BackendConfig
---@alias runner_conf cmake.BackendConfig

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

local function same_file(src, target)
  local source = vim.uv.fs_realpath(src)
  return source and source == vim.uv.fs_realpath(target)
end

function utils.copyfile(src, target)
  if not utils.file_exists(src) or same_file(src, target) then
    return
  end

  if not create_parent_directory(target) then
    return
  end

  local ok, err = vim.uv.fs_copyfile(src, target)
  if not ok then
    log.error("Cannot copy " .. src .. " to " .. target .. ": " .. tostring(err))
  end
end

function utils.softlink(src, target)
  if not utils.file_exists(src) or same_file(src, target) then
    return
  end

  local stat = vim.uv.fs_lstat(target)
  if stat then
    if stat.type == "link" then
      if vim.uv.fs_readlink(target) == src then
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

  local ok, err = vim.uv.fs_symlink(src, target)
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
  require("cmake-tools.process").stop(
    utils.get_executor(executor_data.name),
    "executor",
    executor_data.opts
  )
end

---@param runner_data runner_conf
function utils.stop_runner(runner_data)
  require("cmake-tools.process").stop(
    utils.get_runner(runner_data.name),
    "runner",
    runner_data.opts
  )
end

--- Check if exists active job.
---@param runner_data executor_conf the runner
---@param executor_data executor_conf the executor
-- @return true if exists else false
function utils.has_active_job(runner_data, executor_data)
  local backend = utils.get_executor(executor_data.name)
  return require("cmake-tools.process").is_active(backend)
    or backend.has_active_job(executor_data.opts)
end

---Apply wrap_call to a command, prepending the wrapper command and its arguments
---@param wrap_call string[]|nil table of wrapper command and its arguments
---@param cmd string the original command
---@param args string[] the original arguments
---@return string cmd the new command
---@return string[] args the new arguments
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
---@param env cmake.Environment environment variables
---@param args string[] arguments to the executable
---@param cwd string the directory to run in
---@param runner runner_conf the executor or runner
---@param callback? cmake.Callback
---@return nil
function utils.run(cmd, env_script, env, args, cwd, runner, callback)
  return require("cmake-tools.process").dispatch({
    role = "runner",
    cmd = cmd,
    env_script = env_script,
    env = env,
    args = args,
    cwd = cwd,
    backend = runner,
  }, utils.get_runner, utils.save_all_named_buffers, callback)
end

---Run a CMake command with the selected executor.
---@param cmd string
---@param env_script string
---@param env cmake.Environment
---@param args string[]
---@param cwd string
---@param executor executor_conf
---@param callback? cmake.Callback
function utils.execute(cmd, env_script, env, args, cwd, executor, callback)
  return require("cmake-tools.process").dispatch({
    role = "executor",
    cmd = cmd,
    env_script = env_script,
    env = env,
    args = args,
    cwd = cwd,
    backend = executor,
  }, utils.get_executor, utils.save_all_named_buffers, callback)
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
  for x in string.gmatch(s .. delimiter1, "(.-)" .. delimiter1) do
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
