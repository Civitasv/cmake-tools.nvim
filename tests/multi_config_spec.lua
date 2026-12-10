describe("multi-config preset selection contract", function()
  it(
    "uses the selected build preset configuration with default generator configurations",
    function()
      local Config = require("cmake-tools.config")
      local dir = vim.fn.tempname()
      vim.fn.mkdir(dir, "p")
      local data = {
        version = 3,
        configurePresets = {
          { name = "dev", generator = "Ninja Multi-Config", binaryDir = "${sourceDir}/build" },
        },
        buildPresets = {
          { name = "release", configurePreset = "dev", configuration = "Release" },
        },
      }
      vim.fn.writefile({ vim.json.encode(data) }, dir .. "/CMakePresets.json")
      local config = Config:new(require("cmake-tools.const"))
      config.cwd = dir
      config.configure_preset = "dev"
      config.build_preset = "release"
      config:update_build_type()
      vim.fn.delete(dir, "rf")
      assert.equals("Release", config.build_type, "RED: preset configuration")
    end
  )
end)
