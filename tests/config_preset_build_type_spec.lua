describe("Config.update_build_type with multi-config presets", function()
  local dir

  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    local f = assert(io.open(dir .. "/CMakePresets.json", "w"))
    f:write([[{
      "version": 3,
      "configurePresets": [
        { "name": "default", "generator": "Ninja Multi-Config",
          "binaryDir": "${sourceDir}/build",
          "cacheVariables": { "CMAKE_CONFIGURATION_TYPES": "Debug;Release" } }
      ],
      "buildPresets": [
        { "name": "debug", "configurePreset": "default", "configuration": "Debug" },
        { "name": "release", "configurePreset": "default", "configuration": "Release" }
      ]
    }]])
    f:close()
  end)

  after_each(function()
    vim.fn.delete(dir, "rf")
  end)

  it("follows the configuration of the selected build preset", function()
    local const = require("cmake-tools.const")
    local Config = require("cmake-tools.config")
    local config = Config:new(const)
    config.cwd = dir
    config.configure_preset = "default"

    for preset, build_type in pairs({ debug = "Debug", release = "Release" }) do
      config.build_preset = preset
      config:update_build_type()
      assert.are.equal(build_type, config.build_type)
    end
  end)
end)
