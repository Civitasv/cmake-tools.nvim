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
    if terminal.id and vim.api.nvim_buf_is_valid(terminal.id) then
      local ok, chan = pcall(function()
        return vim.bo[terminal.id].channel
      end)
      if ok and type(chan) == "number" and chan > 0 then
        pcall(vim.fn.jobstop, chan)
        vim.wait(20)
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
      vim.wait(20)
    end
    vim.api.nvim_buf_delete(terminal.id, { force = true })
    assert.is_true(vim.wait(5000, function()
      return code ~= nil
    end, 20))
    assert.not_equals(0, code)
    assert.equals(1, count)
  end)
end)
