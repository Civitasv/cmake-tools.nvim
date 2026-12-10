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
end)
