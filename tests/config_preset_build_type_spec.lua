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

  local function replace_presets(generator, cache_variables)
    local f = assert(io.open(dir .. "/CMakePresets.json", "w"))
    local configure = {
      name = "default",
      generator = generator,
      binaryDir = "${sourceDir}/build",
      cacheVariables = cache_variables,
    }
    f:write(vim.json.encode({
      version = 3,
      configurePresets = { configure },
      buildPresets = {
        { name = "debug", configurePreset = "default", configuration = "Debug" },
        { name = "release", configurePreset = "default", configuration = "Release" },
      },
    }))
    f:close()
  end

  local function get_build_type()
    local config = require("cmake-tools.config"):new(require("cmake-tools.const"))
    config.cwd = dir
    config.configure_preset = "default"
    config.build_preset = "release"
    config:update_build_type()
    return config.build_type
  end

  for _, generator in ipairs({ "Ninja Multi-Config", "Xcode", "Visual Studio 17 2022" }) do
    it("uses the selected configuration with implicit defaults for " .. generator, function()
      replace_presets(generator)
      assert.are.equal("Release", get_build_type())
    end)
  end

  it("retains the configured type for single-config generators", function()
    replace_presets("Ninja", { CMAKE_BUILD_TYPE = "Debug" })
    assert.are.equal("Debug", get_build_type())
  end)

  it(
    "retains the configured type if an explicit configuration list excludes the selected type",
    function()
      replace_presets("Ninja Multi-Config", { CMAKE_CONFIGURATION_TYPES = "Debug;RelWithDebInfo" })
      assert.are.equal("Debug", get_build_type())
    end
  )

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

  for _, generator in ipairs({ "Ninja Multi-Config", "Xcode", "Visual Studio 17 2022" }) do
    it(
      "honors inherited multi-config generator without explicit configuration list: " .. generator,
      function()
        local f = assert(io.open(dir .. "/CMakePresets.json", "w"))
        f:write(vim.json.encode({
          version = 3,
          configurePresets = {
            {
              name = "base",
              hidden = true,
              generator = generator,
              binaryDir = "${sourceDir}/build",
            },
            {
              name = "default",
              inherits = "base",
            },
          },
          buildPresets = {
            { name = "debug", configurePreset = "default", configuration = "Debug" },
            { name = "release", configurePreset = "default", configuration = "Release" },
          },
        }))
        f:close()
        assert.are.equal("Release", get_build_type())
      end
    )
  end

  it(
    "clears stale variant metadata and ignores build presets for other configure presets",
    function()
      local f = assert(io.open(dir .. "/CMakePresets.json", "w"))
      f:write(vim.json.encode({
        version = 3,
        configurePresets = {
          { name = "first", generator = "Ninja Multi-Config", binaryDir = "${sourceDir}/first" },
          { name = "second", generator = "Ninja Multi-Config", binaryDir = "${sourceDir}/second" },
        },
        buildPresets = {
          { name = "first-release", configurePreset = "first", configuration = "Release" },
        },
      }))
      f:close()

      local config = require("cmake-tools.config"):new(require("cmake-tools.const"))
      config.cwd = dir
      config.variant = { buildType = "Debug", linkage = "Static" }
      config.configure_preset = "first"
      config.build_preset = "first-release"
      config:update_build_type()
      assert.are.equal("Release", config.build_type)
      assert.is_nil(config.variant)

      config.configure_preset = "second"
      config:update_build_type()
      assert.are.equal("Debug", config.build_type)
    end
  )
end)
