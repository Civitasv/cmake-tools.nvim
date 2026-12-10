describe("File API boundaries", function()
  local dir
  local config
  local Types = require("cmake-tools.types")

  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    config = require("cmake-tools.config"):new(require("cmake-tools.const"))
    config:update_build_dir(dir)
    vim.fn.mkdir(config.reply_directory.filename, "p")
  end)

  after_each(function()
    vim.fn.delete(dir, "rf")
  end)

  local function reply(name, data)
    vim.fn.writefile({ vim.json.encode(data) }, config.reply_directory.filename .. "/" .. name)
  end

  it("reports missing replies and missing launch targets", function()
    assert.equals(Types.CANNOT_FIND_CODEMODEL_FILE, config:get_cmake_files().code)
    assert.equals(Types.CANNOT_FIND_CODEMODEL_FILE, config:get_codemodel_targets().code)
    assert.equals(Types.NOT_SELECT_LAUNCH_TARGET, config:check_launch_target().code)
    reply("codemodel-v2-fixture.json", { configurations = { { name = "Debug", targets = {} } } })
    config.launch_target = "missing"
    assert.equals(Types.NOT_A_LAUNCH_TARGET, config:check_launch_target().code)
  end)

  it("does not allow a library to be selected as an executable", function()
    reply("codemodel-v2-fixture.json", {
      configurations = {
        { name = "Debug", targets = { { name = "lib", jsonFile = "target-lib.json" } } },
      },
    })
    reply("target-lib.json", { name = "lib", type = "STATIC_LIBRARY" })
    config.launch_target = "lib"
    assert.equals(Types.NOT_EXECUTABLE, config:check_launch_target().code)
  end)
end)
