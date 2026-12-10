describe("legacy session migration", function()
  it("moves old cache files and keeps a newer session on conflict", function()
    local legacy = vim.fn.has("win32") == 1 and "/AppData/Local" or "/.cache"
    local old = vim.fn.expand("~") .. legacy .. "/cmake_tools_nvim"
    local new = vim.fn.stdpath("data") .. "/cmake_tools_nvim"
    vim.fn.mkdir(old, "p")
    vim.fn.mkdir(new, "p")
    vim.fn.writefile({ 'return { launch_target = "legacy" }' }, old .. "/project.lua")
    vim.fn.writefile({ 'return { launch_target = "old" }' }, old .. "/conflict.lua")
    vim.fn.writefile({ 'return { launch_target = "new" }' }, new .. "/conflict.lua")
    local session = require("cmake-tools.session")
    assert.equals("legacy", session.load("/project").launch_target)
    assert.equals("new", session.load("/conflict").launch_target)
    assert.equals(0, vim.fn.filereadable(old .. "/project.lua"))
    assert.equals(1, vim.fn.filereadable(new .. "/project.lua"))
  end)
end)
