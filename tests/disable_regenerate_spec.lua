describe("regenerate option lifecycle", function()
  it("removes a previously registered save handler when regeneration is disabled", function()
    local root = vim.fn.getcwd()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    vim.fn.writefile({ "cmake_minimum_required(VERSION 3.15)" }, dir .. "/CMakeLists.txt")
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    local cmake = require("cmake-tools")
    cmake.setup({
      cmake_use_preset = false,
      cmake_regenerate_on_save = true,
      cmake_virtual_text_support = false,
    })
    local opts = { group = "cmaketools", event = "BufWritePre" }
    assert.is_true(#vim.api.nvim_get_autocmds(opts) > 0)
    cmake.setup({
      cmake_use_preset = false,
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
    })
    local count = #vim.api.nvim_get_autocmds(opts)
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
    assert.equals(0, count, "RED: disabled regeneration handler retained")
  end)
end)
