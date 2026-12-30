describe("configuration and preset contracts", function()
  local dir
  local parent

  local function write_json(name, value)
    vim.fn.writefile({ vim.json.encode(value) }, dir .. "/" .. name)
  end

  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    parent = vim.env.CMAKE_TOOLS_TEST_PRESET_PARENT
  end)

  after_each(function()
    vim.env.CMAKE_TOOLS_TEST_PRESET_PARENT = parent
    vim.fn.delete(dir, "rf")
  end)

  it("includes user and project presets and expands parent environment include paths", function()
    local Presets = require("cmake-tools.presets")
    vim.env.CMAKE_TOOLS_TEST_PRESET_PARENT = dir .. "/parent.json"
    write_json("parent.json", {
      version = 7,
      configurePresets = {
        {
          name = "parent",
          hidden = true,
          binaryDir = "${sourceDir}/out/${presetName}",
          cacheVariables = { CMAKE_BUILD_TYPE = "Release" },
          environment = { ROOT = "root", CHILD = "$env{ROOT}/child" },
        },
      },
    })
    write_json("CMakePresets.json", {
      version = 7,
      include = { "$penv{CMAKE_TOOLS_TEST_PRESET_PARENT}" },
      configurePresets = {
        { name = "shared", inherits = "parent" },
      },
    })
    write_json("CMakeUserPresets.json", {
      version = 7,
      configurePresets = {
        { name = "local", inherits = "parent" },
      },
    })
    local presets = Presets:parse(dir)
    local names = presets:get_configure_preset_names()
    table.sort(names)
    assert.same({ "local", "shared" }, names)
    local local_preset = presets:get_configure_preset("local")
    assert.equals("Release", local_preset:get_build_type())
    assert.equals("root/child", local_preset.environment.CHILD)
    assert.equals("./out/local", local_preset.binaryDirExpanded)
    assert.is_false(presets:get_build_preset("None"):is_valid())
    assert.is_false(presets:get_test_preset("None"):isValid())
  end)

  it("filters hidden and disabled presets and their associated build presets", function()
    local Presets = require("cmake-tools.presets")
    write_json("CMakePresets.json", {
      version = 3,
      configurePresets = {
        { name = "visible", condition = { type = "inList", string = "foo", list = { "foo" } } },
        { name = "disabled", condition = { type = "equals", lhs = "a", rhs = "b" } },
        { name = "hidden", hidden = true },
      },
      buildPresets = {
        { name = "build-visible", configurePreset = "visible" },
        { name = "build-disabled", configurePreset = "disabled" },
      },
    })
    local presets = Presets:parse(dir)
    assert.same({ "visible" }, presets:get_configure_preset_names())
    assert.is_nil(presets:get_configure_preset("disabled"))
    assert.is_not_nil(presets:get_configure_preset("disabled", { include_disabled = true }))
    assert.is_not_nil(presets:get_configure_preset("hidden", { include_hidden = true }))
    local names = presets:get_build_preset_names({ include_disabled = false })
    table.sort(names)
    assert.same({ "None", "build-visible" }, names)
    names = presets:get_build_preset_names({ include_disabled = true })
    table.sort(names)
    assert.same({ "None", "build-disabled", "build-visible" }, names)
  end)

  it("deduplicates repeated preset includes", function()
    local Presets = require("cmake-tools.presets")
    write_json("common.json", {
      version = 4,
      configurePresets = { { name = "common" } },
    })
    write_json("one.json", { version = 4, include = { "common.json" } })
    write_json("two.json", { version = 4, include = { "common.json" } })
    write_json("CMakePresets.json", {
      version = 4,
      include = { "one.json", "two.json" },
      configurePresets = { { name = "main" } },
    })
    local names = Presets:parse(dir):get_configure_preset_names()
    table.sort(names)
    assert.same({ "common", "main" }, names)
  end)

  it("reads a UTF-8 BOM preset file", function()
    local Presets = require("cmake-tools.presets")
    local json = vim.json.encode({ version = 3, configurePresets = { { name = "dev" } } })
    vim.fn.writefile({ "\239\187\191" .. json }, dir .. "/CMakePresets.json", "b")
    assert.same({ "dev" }, Presets:parse(dir):get_configure_preset_names())
  end)

  it("parses YAML variants, combines choices and constructs build definitions", function()
    local variants = require("cmake-tools.variants")
    vim.fn.writefile({
      "buildType:",
      "  default: debug",
      "  choices:",
      "    debug:",
      "      short: Debug",
      "      long: Debug symbols",
      "      buildType: Debug",
      "    release:",
      "      short: Release",
      "      long: Optimized",
      "      buildType: Release",
      "linkage:",
      "  default: static",
      "  choices:",
      "    static:",
      "      short: Static",
      "      long: Static library",
      "      linkage: static",
      "    shared:",
      "      short: Shared",
      "      long: Shared library",
      "      linkage: shared",
    }, dir .. "/cmake-variants.yaml")
    local defaults, choices = variants.get({ long = { show = true, max_length = 40 } }, dir)
    assert.same({ buildType = "debug", linkage = "static" }, defaults.kv)
    assert.equals(4, #choices)
    local args = variants.build_arglist("Debug + Shared", dir)
    table.sort(args)
    assert.same({ "-DBUILD_SHARED_LIBS=ON", "-DCMAKE_BUILD_TYPE=Debug" }, args)
    assert.is_true(variants.debuggable("Debug + Shared", dir))
    assert.is_false(variants.debuggable("Release + Static", dir))
  end)

  it("uses global kits only when no local kits exist and retains toolchain flags", function()
    local kits = require("cmake-tools.kits")
    local missing_global = dir .. "/does-not-exist.json"
    assert.is_nil(kits.parse(missing_global, dir))
    assert.same({}, kits.get(missing_global, dir))
    local global = dir .. "/global.json"
    write_json("global.json", { { name = "global", generator = "Ninja" } })
    assert.same({ "global" }, kits.get(global, dir))
    write_json("CMakeKits.json", {
      {
        name = "local",
        generator = "Ninja",
        toolchainFile = "toolchain.cmake",
        environmentSetupScript = "setup",
        environmentVariables = { MODE = "dev" },
        cmakeSettings = { FEATURE = true },
      },
    })
    assert.same({ "local" }, kits.get(global, dir))
    local opts = kits.build_env_and_args("local", false, dir, global)
    table.sort(opts.args)
    assert.same(
      { "-DCMAKE_TOOLCHAIN_FILE:FILEPATH=toolchain.cmake", "-DFEATURE:BOOL=TRUE", "-GNinja" },
      opts.args
    )
    assert.equals("setup", opts.env_script)
    assert.same({ MODE = "dev" }, opts.env)
  end)

  it("expands kit and variant macros without replacing the stored template", function()
    local Config = require("cmake-tools.config")
    local const = require("cmake-tools.const")
    local config = Config:new(const)
    config.cwd = dir
    local template = dir .. "/out/${kit}/${kitGenerator}/${variant:buildType}"
    config:update_build_dir(template, template)
    config.kit = "gcc"
    config.variant = { buildType = "Release" }
    local expanded = config:prepare_build_directory({ { name = "gcc", generator = "Ninja" } })
    assert.equals(vim.fs.normalize(dir .. "/out/gcc/Ninja/Release"), vim.fs.normalize(expanded))
    assert.equals(
      vim.fs.normalize(template),
      vim.fs.normalize(config:no_expand_build_directory_path())
    )
  end)

  it("reports missing File API replies and creates both query files", function()
    local Config = require("cmake-tools.config")
    local Types = require("cmake-tools.types")
    local config = Config:new(require("cmake-tools.const"))
    config.cwd = dir
    config:update_build_dir(dir .. "/build")
    assert.equals(Types.NOT_CONFIGURED, config:get_codemodel_targets().code)
    assert.is_true(config:generate_build_directory():is_ok())
    assert.equals(1, vim.fn.filereadable(config.query_directory.filename .. "/codemodel-v2"))
    assert.equals(1, vim.fn.filereadable(config.query_directory.filename .. "/cmakeFiles-v1"))
    vim.fn.mkdir(config.reply_directory.filename, "p")
    assert.equals(Types.CANNOT_FIND_CODEMODEL_FILE, config:get_codemodel_targets().code)
  end)

  it("resolves both absolute and relative executable artifacts", function()
    local Config = require("cmake-tools.config")
    local Types = require("cmake-tools.types")
    local config = Config:new(require("cmake-tools.const"))
    config.cwd = dir
    config:update_build_dir(dir)
    local path = dir .. "/app"
    local info = { artifacts = { { path = "app" } } }
    assert.equals(
      Types.SELECTED_LAUNCH_TARGET_NOT_BUILT,
      config:get_launch_target_from_info(info).code
    )
    vim.fn.writefile({ "fixture" }, path)
    assert.equals(
      vim.fs.normalize(path),
      vim.fs.normalize(config:get_launch_target_from_info(info).data)
    )
    info.artifacts[1].path = path
    assert.equals(
      vim.fs.normalize(path),
      vim.fs.normalize(config:get_launch_target_from_info(info).data)
    )
  end)
end)
