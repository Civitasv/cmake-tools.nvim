describe("Windows native terminal shell", function()
  local dir
  local terminal
  local opts
  local previous_shell

  before_each(function()
    assert.equals(1, vim.fn.has("win32"))
    dir = vim.fs.normalize(vim.fn.tempname()) .. " project"
    vim.fn.mkdir(dir, "p")
    -- The isolated editor has never started interactively; create its data root.
    vim.fn.mkdir(vim.fn.stdpath("data"), "p")
    terminal = require("cmake-tools.terminal")
    opts = vim.deepcopy(require("cmake-tools.const").cmake_runner.default_opts.terminal)
    opts.use_shell_alias = false
    previous_shell = vim.o.shell
    vim.o.shell = "cmd.exe"
  end)

  after_each(function()
    if terminal.id and vim.api.nvim_buf_is_valid(terminal.id) then
      vim.api.nvim_buf_delete(terminal.id, { force = true })
    end
    terminal.id = nil
    vim.o.shell = previous_shell
    vim.fn.delete(dir, "rf")
  end)

  it("runs commands with spaces in the cwd and propagates exit codes", function()
    local code
    local function done(value)
      code = value
    end
    terminal.run(
      "cmake",
      "",
      {},
      { "-E", "touch", "two words.txt" },
      dir,
      opts,
      done,
      function() end
    )
    local completed = vim.wait(10000, function()
      return code ~= nil
    end, 20)
    local output = vim.api.nvim_buf_get_lines(terminal.id, 0, -1, false)
    assert.is_true(completed, table.concat(output, "\n"))
    assert.equals(0, code)
    assert.equals(1, vim.fn.filereadable(dir .. "/two words.txt"))
    code = nil
    terminal.run("cmake", "", {}, { "-E", "false" }, dir, opts, done, function() end)
    assert.is_true(vim.wait(10000, function()
      return code ~= nil
    end, 20))
    assert.equals(1, code)
  end)
end)
