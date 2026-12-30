describe("session restoration contract", function()
  it("restores the resolved build directory even when base settings were unchanged", function()
    local Config = require("cmake-tools.config")
    local session = require("cmake-tools.session")
    local config = Config:new(require("cmake-tools.const"))
    local dir = vim.fn.tempname()
    local result = session.update(config, { build_directory = dir })
    assert.equals(vim.fs.normalize(dir), vim.fs.normalize(result:build_directory_path()))
  end)

  it("round-trips absolute build paths while keeping File API joins native", function()
    local Config = require("cmake-tools.config")
    local session = require("cmake-tools.session")
    local Path = require("cmake-tools.fs_path")
    local dir = vim.fn.tempname():gsub("\\", "/") .. " build"
    local native = Path:new(dir).filename
    local config =
      session.update(Config:new(require("cmake-tools.const")), { build_directory = dir })
    assert.equals(dir, config:build_directory_path())
    assert.equals(native, config.build_directory.filename)
    assert.equals(
      Path:new(native, ".cmake", "api", "v1", "query").filename,
      config.query_directory.filename
    )
    assert.equals(
      Path:new(native, ".cmake", "api", "v1", "reply").filename,
      config.reply_directory.filename
    )
    config:update_build_dir(native)
    assert.equals(native, config:build_directory_path())
  end)
end)
