---@class cmake.Job
---@field command string
---@field pid? integer
---@field is_shutdown boolean
---@field result fun(self:cmake.Job):string[]
---@field stop fun(self:cmake.Job)
---@field _stdout_lines string[]
---@field _system? vim.SystemObj

---@class cmake.JobOptions
---@field command string
---@field args? string[]
---@field cwd? string
---@field env? cmake.Environment|string[]
---@field on_stdout? fun(err:string?,line:string?)
---@field on_stderr? fun(err:string?,line:string?)
---@field on_exit? fun(job:cmake.Job,code:integer,signal:integer)

local Job = {}

local function normalize_env(env)
  if type(env) ~= "table" or next(env) == nil then
    return nil
  end
  local normalized = {}
  for k, v in pairs(env) do
    if type(k) == "number" and type(v) == "string" then
      local key, val = v:match("^([^=]+)=(.*)$")
      if key then
        normalized[key] = val
      end
    else
      normalized[tostring(k)] = tostring(v)
    end
  end
  if next(normalized) == nil then
    return nil
  end
  return normalized
end

local function make_line_emitter(callback, collector)
  local buffer = ""
  local function emit_line(line)
    if collector then
      table.insert(collector, line)
    end
    if type(callback) == "function" then
      vim.schedule(function()
        callback(nil, line)
      end)
    end
  end

  local function push(err, data)
    if err then
      if type(callback) == "function" then
        vim.schedule(function()
          callback(err, nil)
        end)
      end
      return
    end
    if not data then
      if buffer ~= "" then
        local tail = buffer:gsub("\r$", "")
        buffer = ""
        emit_line(tail)
      end
      return
    end
    buffer = buffer .. data
    while true do
      local newline = buffer:find("\n", 1, true)
      if not newline then
        break
      end
      local line = buffer:sub(1, newline - 1):gsub("\r$", "")
      buffer = buffer:sub(newline + 1)
      emit_line(line)
    end
  end

  local function flush()
    if buffer ~= "" then
      local tail = buffer:gsub("\r$", "")
      buffer = ""
      emit_line(tail)
    end
  end

  return push, flush
end

---@param opts cmake.JobOptions
---@return cmake.Job
function Job.start(opts)
  local argv = { opts.command }
  if opts.args then
    vim.list_extend(argv, opts.args)
  end

  local stdout_lines = {}
  local push_stdout, flush_stdout = make_line_emitter(opts.on_stdout, stdout_lines)
  local push_stderr, flush_stderr = make_line_emitter(opts.on_stderr, nil)

  local handle = {
    command = opts.command,
    pid = nil,
    is_shutdown = false,
    _stdout_lines = stdout_lines,
    _system = nil,
  }

  function handle:result()
    return self._stdout_lines
  end

  function handle:stop()
    if self.is_shutdown then
      return
    end
    self.is_shutdown = true
    if self.pid then
      local ok, children = pcall(vim.api.nvim_get_proc_children, self.pid)
      if ok and type(children) == "table" then
        for _, child_pid in ipairs(children) do
          pcall(vim.uv.kill, child_pid, 9)
        end
      end
    end
    if self._system then
      pcall(function()
        self._system:kill(9)
      end)
    end
  end

  ---@cast handle cmake.Job
  local sys = vim.system(argv, {
    cwd = opts.cwd,
    env = normalize_env(opts.env),
    text = true,
    stdout = push_stdout,
    stderr = push_stderr,
  }, function(obj)
    handle.is_shutdown = true
    flush_stdout()
    flush_stderr()
    if type(opts.on_exit) == "function" then
      vim.schedule(function()
        opts.on_exit(handle, obj.code, obj.signal)
      end)
    end
  end)

  handle._system = sys
  handle.pid = sys.pid
  return handle
end

return Job
