describe("minimum supported Neovim compile database contract", function()
  it("copies the database on the documented minimum version", function()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    local source = dir .. "/compile_commands.json"
    local target = dir .. "/nested/compile_commands.json"
    vim.fn.writefile({ "[]" }, source)
    local ok, err = pcall(require("cmake-tools.utils").copyfile, source, target)
    if not ok then
      vim.fn.delete(dir, "rf")
      assert.is_truthy(tostring(err):find("field 'fs'", 1, true), tostring(err))
      assert.is_true(ok, "RED: minimum Neovim copy uses unavailable vim.fs")
    end
    assert.same({ "[]" }, vim.fn.readfile(target))
    vim.fn.delete(dir, "rf")
  end)
end)
