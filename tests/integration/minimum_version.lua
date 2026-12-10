describe("documented minimum Neovim version", function()
  it("loads and initializes the plugin without compatibility shims", function()
    local cmake = require("cmake-tools")
    cmake.setup({ cmake_regenerate_on_save = false, cmake_virtual_text_support = false })
    assert.is_function(cmake.generate)
  end)

  it("can copy a compile database to a nested directory", function()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    local source = dir .. "/compile_commands.json"
    local target = dir .. "/nested/compile_commands.json"
    vim.fn.writefile({ "[]" }, source)
    require("cmake-tools.utils").copyfile(source, target)
    assert.same({ "[]" }, vim.fn.readfile(target))
    vim.fn.delete(dir, "rf")
  end)
end)
