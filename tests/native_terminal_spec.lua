describe("native terminal execution", function()
  local dir
  local terminal
  local opts
  local shell

  before_each(function()
    dir = vim.fn.tempname() .. " terminal project"
    vim.fn.mkdir(dir, "p")
    terminal = require("cmake-tools.terminal")
    opts = vim.deepcopy(require("cmake-tools.const").cmake_executor.default_opts.terminal)
    opts.focus = false
    opts.use_shell_alias = false
    shell = vim.o.shell
    vim.o.shell = "/bin/sh"
  end)

  after_each(function()
    terminal.stop(opts)
    if terminal.id and vim.api.nvim_buf_is_valid(terminal.id) then
      local ok, chan = pcall(function()
        return vim.bo[terminal.id].channel
      end)
      if ok and type(chan) == "number" and chan > 0 then
        pcall(vim.fn.jobstop, chan)
        vim.fn.jobwait({ chan }, 1000)
      end
      vim.api.nvim_buf_delete(terminal.id, { force = true })
    end
    terminal.id = nil
    vim.o.shell = shell
    vim.fn.delete(dir, "rf")
  end)

  it("executes real shell commands and reports success and failure", function()
    local code
    terminal.run("cmake", "", {}, { "-E", "true" }, dir, opts, function(value)
      code = value
    end, function() end)
    assert.is_true(vim.wait(10000, function()
      return code ~= nil
    end, 20))
    assert.equals(0, code)
    code = nil
    terminal.run("cmake", "", {}, { "-E", "false" }, dir, opts, function(value)
      code = value
    end, function() end)
    assert.is_true(vim.wait(10000, function()
      return code ~= nil
    end, 20))
    assert.equals(1, code)
  end)

  it("interrupts an active command and permits a later command", function()
    local code
    local count = 0
    local function done(value)
      code = value
      count = count + 1
    end
    terminal.run("cmake", "", {}, { "-E", "sleep", "20" }, dir, opts, done, function() end)
    assert.is_true(vim.wait(5000, function()
      local pid = vim.api.nvim_buf_get_var(terminal.id, "terminal_job_pid")
      return #vim.api.nvim_get_proc_children(pid) > 0
    end, 20))
    assert.is_true(terminal.has_active_job(opts))
    terminal.stop(opts)
    assert.is_true(vim.wait(10000, function()
      return code ~= nil
    end, 20))
    assert.not_equals(0, code)
    assert.equals(1, count)
    code = nil
    terminal.run("cmake", "", {}, { "-E", "true" }, dir, opts, done, function() end)
    assert.is_true(vim.wait(10000, function()
      return code ~= nil
    end, 20))
    assert.equals(0, code)
    assert.equals(2, count)
  end)

  it("executes an environment setup script before the target command", function()
    local script = dir .. "/inspect.cmake"
    vim.fn.writefile({
      'file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/result.txt" "$ENV{MODE}")',
    }, script)
    local code
    terminal.run("cmake", "export MODE=script", {}, { "-P", script }, dir, opts, function(value)
      code = value
    end, function() end)
    assert.is_true(vim.wait(10000, function()
      return code ~= nil
    end, 20))
    assert.equals(0, code)
    assert.same({ "script" }, vim.fn.readfile(dir .. "/result.txt"))
  end)

  it("preserves literal shell metacharacters and spaces in arguments and environment", function()
    local script = dir .. "/inspect.cmake"
    vim.fn.writefile({
      'file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/literal.txt" "$ENV{MODE}|${CMAKE_ARGV3}|${CMAKE_ARGV4}")',
    }, script)
    local code
    terminal.run(
      "cmake",
      "",
      { MODE = "two words" },
      { "-P", script, "$HOME;literal", "" },
      dir,
      opts,
      function(value)
        code = value
      end,
      function() end
    )
    assert.is_true(vim.wait(10000, function()
      return code ~= nil
    end, 20))
    assert.equals(0, code)
    assert.same({ "two words|$HOME;literal|" }, vim.fn.readfile(dir .. "/literal.txt"))
  end)

  it("reports failure when the terminal is closed during a task", function()
    local code
    local count = 0
    terminal.run("cmake", "", {}, { "-E", "sleep", "20" }, dir, opts, function(value)
      count = count + 1
      code = value
    end, function() end)
    assert.is_true(vim.wait(5000, function()
      local pid = vim.api.nvim_buf_get_var(terminal.id, "terminal_job_pid")
      return #vim.api.nvim_get_proc_children(pid) > 0
    end, 20))
    local chan = vim.bo[terminal.id].channel
    if type(chan) == "number" and chan > 0 then
      pcall(vim.fn.jobstop, chan)
      vim.fn.jobwait({ chan }, 1000)
    end
    vim.api.nvim_buf_delete(terminal.id, { force = true })
    assert.is_true(vim.wait(5000, function()
      return code ~= nil
    end, 20))
    assert.not_equals(0, code)
    assert.equals(1, count)
  end)

  it("releases a runner after terminal Ctrl-C and accepts a new job", function()
    if vim.fn.executable("/bin/zsh") == 1 then
      vim.o.shell = "/bin/zsh"
    end
    local utils = require("cmake-tools.utils")
    local process = require("cmake-tools.process")
    local runner = { name = "terminal", opts = opts }
    local results = {}
    local function done(result)
      table.insert(results, result)
    end
    local function has_cmake_descendant(pid)
      for _, child in ipairs(vim.api.nvim_get_proc_children(pid) or {}) do
        local proc = vim.api.nvim_get_proc(child)
        if proc and proc.name == "cmake" then
          return true
        end
        if has_cmake_descendant(child) then
          return true
        end
      end
      return false
    end
    utils.run("cmake", "", {}, { "-E", "sleep", "15" }, dir, runner, done)
    assert.is_true(vim.wait(4000, function()
      if not terminal.has_active_job() then
        return false
      end
      local pid = vim.api.nvim_buf_get_var(terminal.id, "terminal_job_pid")
      return has_cmake_descendant(pid)
    end, 20))
    vim.api.nvim_chan_send(vim.bo[terminal.id].channel, "\003")
    assert.is_true(vim.wait(3000, function()
      return #results == 1
    end))
    assert.is_false(results[1]:is_ok())
    assert.is_false(process.is_active(terminal))
    utils.run("cmake", "", {}, { "-E", "true" }, dir, runner, done)
    assert.is_true(vim.wait(3000, function()
      return #results == 2
    end))
    assert.is_true(results[2]:is_ok())
  end)

  it("cancels a pending editable command once, before a child exists", function()
    local results = {}
    local function done(code)
      table.insert(results, code)
    end
    opts.do_not_add_newline = true
    terminal.run("cmake", "", {}, { "-E", "false" }, dir, opts, done)
    local pending = terminal.id
    local channel = vim.bo[pending].channel
    local closed = false
    vim.api.nvim_create_autocmd("TermClose", {
      buffer = pending,
      once = true,
      callback = function()
        closed = true
        terminal.stop(opts) -- a TermClose hook can re-enter cancellation
      end,
    })
    terminal.stop(opts)
    terminal.stop(opts)
    assert.is_true(closed)
    assert.is_false(vim.api.nvim_buf_is_valid(pending))
    assert.not_equals(-1, vim.fn.jobwait({ channel }, 0)[1])
    assert.equals(1, #results)
    assert.not_equals(0, results[1])
    opts.do_not_add_newline = false
    terminal.run("cmake", "", {}, { "-E", "true" }, dir, opts, done)
    assert.is_true(vim.wait(3000, function()
      return #results == 2
    end))
    assert.equals(0, results[2])
  end)

  it("allows showing and closing the terminal after stopping a pending command", function()
    local code
    opts.do_not_add_newline = true
    terminal.run("cmake", "", {}, { "-E", "true" }, dir, opts, function(value)
      code = value
    end)
    local pending = terminal.id
    assert.is_not_nil(pending)
    terminal.stop(opts)
    assert.equals(130, code)
    assert.is_nil(terminal.id)
    assert.is_false(vim.api.nvim_buf_is_valid(pending))
    assert.is_true(pcall(terminal.show, opts))
    assert.is_true(pcall(terminal.close, opts))

    opts.do_not_add_newline = false
    code = nil
    terminal.run("cmake", "", {}, { "-E", "true" }, dir, opts, function(value)
      code = value
    end)
    assert.is_true(vim.wait(5000, function()
      return code ~= nil
    end, 20))
    assert.equals(0, code)
    vim.api.nvim_buf_delete(terminal.id, { force = true })
    assert.is_true(pcall(terminal.show, opts))
    assert.is_nil(terminal.id)
    assert.is_true(pcall(terminal.close, opts))
  end)

  it("keeps the runner locked across brief env_script children and builtin waits", function()
    if vim.fn.executable("/bin/zsh") == 1 then
      vim.o.shell = "/bin/zsh"
    end
    local utils = require("cmake-tools.utils")
    local process = require("cmake-tools.process")
    local Types = require("cmake-tools.types")
    local gate = dir .. "/gate.fifo"
    local step1 = dir .. "/step1.txt"
    local marker = dir .. "/completed.txt"
    assert.equals(0, vim.system({ "mkfifo", gate }):wait().code)

    local env_script = "cmake -E sleep 0.1 && cmake -E touch step1.txt && read _ < gate.fifo"
    local runner = { name = "terminal", opts = opts }
    local first_result
    local marker_at_callback
    local function on_first(res)
      marker_at_callback = vim.fn.filereadable(marker)
      first_result = res
    end
    utils.run("cmake", env_script, {}, { "-E", "touch", "completed.txt" }, dir, runner, on_first)

    assert.is_true(vim.wait(5000, function()
      return vim.fn.filereadable(step1) == 1
    end, 20))
    -- Wait well past the old 150ms no-child heuristic while the shell blocks in builtin `read`.
    vim.wait(350, function()
      return first_result ~= nil
    end, 25)
    assert.is_nil(first_result)
    assert.is_true(process.is_active(terminal))

    local concurrent_result
    utils.run("cmake", "", {}, { "-E", "true" }, dir, runner, function(res)
      concurrent_result = res
    end)
    assert.is_not_nil(concurrent_result)
    assert.equals(Types.ANOTHER_JOB_RUNNING, concurrent_result.code)

    local unblocker = vim.system({ "sh", "-c", 'printf "go\\n" > "$1"', "sh", gate })
    assert.is_true(vim.wait(5000, function()
      return first_result ~= nil
    end, 20))
    unblocker:wait(2000)
    assert.is_true(first_result:is_ok(), first_result.message)
    assert.equals(1, marker_at_callback)
    assert.is_false(process.is_active(terminal))

    local followup_result
    utils.run("cmake", "", {}, { "-E", "true" }, dir, runner, function(res)
      followup_result = res
    end)
    assert.is_true(vim.wait(5000, function()
      return followup_result ~= nil
    end, 20))
    assert.is_true(followup_result:is_ok(), followup_result.message)
  end)

  it("configures Ninja with literal kit arguments and environment", function()
    local root = vim.fn.getcwd()
    vim.fn.writefile({
      "cmake_minimum_required(VERSION 3.15)",
      "project(kit NONE)",
      'file(WRITE "actual" "$ENV{MODE}|${LABEL}|${CMAKE_GENERATOR}")',
    }, dir .. "/CMakeLists.txt")
    vim.fn.writefile({
      vim.json.encode({
        {
          name = "test",
          generator = "Ninja",
          environmentVariables = { MODE = "a b" },
          cmakeSettings = { LABEL = "two words" },
        },
      }),
    }, dir .. "/CMakeKits.json")
    vim.cmd.cd(vim.fn.fnameescape(dir))
    local cmake = require("cmake-tools")
    cmake.setup({
      cmake_executor = { name = "terminal" },
      cmake_regenerate_on_save = false,
      cmake_compile_commands_options = { action = "none" },
    })
    cmake.get_config().kit = "test"
    local result
    cmake.generate({}, function(value)
      result = value
    end)
    vim.wait(10000, function()
      return result ~= nil
    end)
    vim.cmd.cd(vim.fn.fnameescape(root))
    assert.is_true(result:is_ok(), result.message)
    assert.same({ "a b|two words|Ninja" }, vim.fn.readfile(dir .. "/actual"))
  end)
end)
