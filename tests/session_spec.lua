describe("session.update", function()
  it("restores a saved build directory without base settings", function()
    local const = require("cmake-tools.const")
    local Config = require("cmake-tools.config")
    local session = require("cmake-tools.session")
    local dir = vim.fn.tempname()

    local config = session.update(Config:new(const), { build_directory = dir })

    assert.are.equal(dir, config:build_directory_path())
  end)
end)
