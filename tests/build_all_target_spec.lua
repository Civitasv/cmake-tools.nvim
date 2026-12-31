describe("synthetic all build target contract", function()
  local root = vim.fn.getcwd()
  local dir
  local cmake
  local utils
  local Types = require("cmake-tools.types")
  local Result = require("cmake-tools.result")
  local old_execute
  local old_select

  local function write_reply(config, name, data)
    vim.fn.mkdir(config.reply_directory.filename, "p")
    vim.fn.writefile({ vim.json.encode(data) }, config.reply_directory.filename .. "/" .. name)
  end

  local function setup_fixture(config, opts)
    opts = opts or {}
    local targets = {
      { name = "app", jsonFile = "target-app.json" },
      { name = "extra", jsonFile = "target-extra.json" },
    }
    if opts.include_all_build then
      table.insert(targets, { name = "ALL_BUILD", jsonFile = "target-all-build.json" })
    end
    write_reply(config, "codemodel-v2-fixture.json", {
      configurations = { { name = "Debug", targets = targets } },
    })
    write_reply(config, "target-app.json", {
      name = "app",
      type = "EXECUTABLE",
      paths = { build = "." },
      artifacts = { { path = "app" } },
    })
    write_reply(config, "target-extra.json", {
      name = "extra",
      type = "UTILITY",
      paths = { build = "." },
    })
    if opts.include_all_build then
      write_reply(config, "target-all-build.json", {
        name = "ALL_BUILD",
        type = "UTILITY",
        paths = { build = "." },
      })
    end
    if opts.generator then
      write_reply(config, "index-2026-01-01T00-00-00-0000.json", {
        cmake = {
          generator = {
            name = opts.generator,
            multiConfig = opts.multiConfig == true,
          },
        },
        reply = {
          ["codemodel-v2"] = { jsonFile = "codemodel-v2-fixture.json" },
        },
      })
    end
  end

  local function capture_build(start)
    local captured
    utils.execute = function(cmd, _, _, args, _, _, callback)
      captured = { cmd = cmd, args = vim.deepcopy(args) }
      if callback then
        callback(Result:new(Types.SUCCESS, nil, "ok"))
      end
    end
    local result
    start(function(value)
      result = value
    end)
    assert.is_true(vim.wait(5000, function()
      return result ~= nil
    end, 10))
    assert.is_true(result:is_ok(), result.message)
    assert.is_not_nil(captured)
    return captured
  end

  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    vim.fn.writefile({
      "cmake_minimum_required(VERSION 3.15)",
      "project(all_target_fixture LANGUAGES C)",
    }, dir .. "/CMakeLists.txt")
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    cmake = require("cmake-tools")
    utils = require("cmake-tools.utils")
    old_execute = utils.execute
    old_select = vim.ui.select
    cmake.setup({
      cmake_use_preset = false,
      cmake_build_directory = dir .. "/build",
      cmake_generate_options = {},
      cmake_build_options = {},
      cmake_compile_commands_options = { action = "none" },
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_executor = { name = "quickfix", opts = { show = "only_on_error" } },
      cmake_runner = { name = "quickfix", opts = { show = "only_on_error" } },
      cmake_notifications = { executor = { enabled = false }, runner = { enabled = false } },
    })
  end)

  after_each(function()
    utils.execute = old_execute
    vim.ui.select = old_select
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
  end)

  it(
    "accepts synthetic all in check_build_target without crashing get_build_target_path",
    function()
      local config = cmake.get_config()
      setup_fixture(config, { generator = "Visual Studio 17 2022", multiConfig = true })

      config.build_target = { "all" }
      local checked = config:check_build_target()
      assert.is_true(checked:is_ok(), checked.message)
      assert.equals("all", checked.data.name)
      assert.equals("UTILITY", checked.data.type)

      local built = config:get_build_target()
      assert.equals(Types.NOT_A_BUILD_TARGET, built.code)
      assert.is_nil(cmake.get_build_target_path())

      config.build_target = "all"
      checked = config:check_build_target()
      assert.is_true(checked:is_ok(), checked.message)
      assert.equals("all", checked.data.name)
    end
  )

  it("still reports unconfigured and missing codemodel errors when build_target is all", function()
    local config = cmake.get_config()
    config.build_target = { "all" }
    assert.equals(Types.NOT_CONFIGURED, config:check_build_target().code)

    vim.fn.mkdir(config.reply_directory.filename, "p")
    assert.equals(Types.CANNOT_FIND_CODEMODEL_FILE, config:check_build_target().code)
  end)

  it("validates multi-target lists and generator-specific ALL_BUILD targets", function()
    local config = cmake.get_config()
    setup_fixture(config, { generator = "Ninja", multiConfig = false })
    vim.fn.writefile({ "fixture" }, config:build_directory_path() .. "/app")

    config.build_target = { "all", "app" }
    local res = config:check_build_target()
    assert.is_true(res:is_ok(), res.message)
    assert.equals("all", res.data.name)

    config.build_target = { "app", "all" }
    res = config:check_build_target()
    assert.is_true(res:is_ok(), res.message)
    assert.equals("app", res.data.name)
    assert.is_true(config:get_build_target():is_ok())

    config.build_target = { "all", "missing" }
    assert.equals(Types.NOT_A_BUILD_TARGET, config:check_build_target().code)

    config.build_target = { "ALL_BUILD" }
    assert.equals(Types.NOT_A_BUILD_TARGET, config:check_build_target().code)

    -- Missing target reply for a real target in a multi-target list fails cleanly.
    vim.fn.delete(config.reply_directory.filename .. "/target-app.json")
    config.build_target = { "all", "app" }
    assert.equals(Types.CANNOT_FIND_CODEMODEL_FILE, config:check_build_target().code)

    -- Visual Studio and Xcode accept ALL_BUILD.
    setup_fixture(config, { generator = "Visual Studio 17 2022", multiConfig = true })
    config.build_target = { "ALL_BUILD" }
    assert.is_true(config:check_build_target():is_ok())

    setup_fixture(config, { generator = "Xcode", multiConfig = true, include_all_build = true })
    config.build_target = { "ALL_BUILD" }
    assert.is_true(config:check_build_target():is_ok())
  end)

  it("omits --target for single synthetic all builds outside targeted presets", function()
    local generators = {
      { generator = "Visual Studio 17 2022", multiConfig = true },
      { generator = "Xcode", multiConfig = true },
      { generator = "Ninja Multi-Config", multiConfig = true },
      { generator = "Ninja", multiConfig = false },
      { generator = "Unix Makefiles", multiConfig = false },
      { generator = nil, multiConfig = false },
    }
    for _, gen in ipairs(generators) do
      local config = cmake.get_config()
      vim.fn.delete(config:build_directory_path(), "rf")
      setup_fixture(config, gen)

      config:set_build_target({ "all" })
      local captured = capture_build(function(done)
        cmake.build({}, done)
      end)
      assert.is_false(vim.tbl_contains(captured.args, "--target"))
      assert.same({ "all" }, config.build_target)

      captured = capture_build(function(done)
        cmake.build({ target = "all" }, done)
      end)
      assert.is_false(vim.tbl_contains(captured.args, "--target"))

      captured = capture_build(function(done)
        cmake.quick_build({ fargs = { "all" } }, done)
      end)
      assert.is_false(vim.tbl_contains(captured.args, "--target"))

      vim.ui.select = function(items, _, choose)
        for index, item in ipairs(items) do
          if item == "all" then
            return choose(item, index)
          end
        end
        error("all choice missing")
      end
      captured = capture_build(function(done)
        cmake.quick_build({ fargs = {} }, done)
      end)
      assert.is_false(vim.tbl_contains(captured.args, "--target"))
    end
  end)

  it("resolves synthetic all in multi-target lists without mutating stored targets", function()
    local config = cmake.get_config()
    setup_fixture(config, { generator = "Visual Studio 17 2022", multiConfig = true })
    local multi = { "all", "extra" }
    config:set_build_target(multi)
    local captured = capture_build(function(done)
      cmake.build({}, done)
    end)
    assert.same(
      { "--build", config:build_directory_path(), "--target", "ALL_BUILD", "extra" },
      captured.args
    )
    assert.same({ "all", "extra" }, multi)
    assert.same({ "all", "extra" }, config.build_target)

    local dup = { "all", "ALL_BUILD" }
    captured = capture_build(function(done)
      cmake.build({ target = dup }, done)
    end)
    assert.same(
      { "--build", config:build_directory_path(), "--target", "ALL_BUILD" },
      captured.args
    )
    assert.same({ "all", "ALL_BUILD" }, dup)

    setup_fixture(config, { generator = "Ninja Multi-Config", multiConfig = true })
    captured = capture_build(function(done)
      cmake.build({}, done)
    end)
    assert.same(
      { "--build", config:build_directory_path(), "--target", "all", "extra" },
      captured.args
    )
    assert.same({ "all", "extra" }, config.build_target)

    setup_fixture(config, { generator = "Xcode", multiConfig = true })
    captured = capture_build(function(done)
      cmake.build({ target = { "extra", "all" } }, done)
    end)
    assert.same(
      { "--build", config:build_directory_path(), "--target", "extra", "ALL_BUILD" },
      captured.args
    )

    setup_fixture(config, { generator = "Green Hills MULTI", multiConfig = false })
    captured = capture_build(function(done)
      cmake.build({ target = { "all", "extra" } }, done)
    end)
    assert.same(
      { "--build", config:build_directory_path(), "--target", "ALL_BUILD", "extra" },
      captured.args
    )

    setup_fixture(config, { generator = "Visual Studio 17 2022", multiConfig = true })
    captured = capture_build(function(done)
      cmake.build({ target = { "ALL_BUILD" } }, done)
    end)
    assert.same(
      { "--build", config:build_directory_path(), "--target", "ALL_BUILD" },
      captured.args
    )
  end)

  it(
    "omits --target for targetless build presets and passes native all to override targeted presets",
    function()
      vim.fn.writefile({
        vim.json.encode({
          version = 4,
          configurePresets = {
            { name = "dev", binaryDir = "${sourceDir}/build" },
          },
          buildPresets = {
            { name = "default-bp", configurePreset = "dev" },
            { name = "extra-bp", configurePreset = "dev", targets = { "extra" } },
          },
        }),
      }, dir .. "/CMakePresets.json")

      local config = cmake.get_config()
      config.base_settings.use_preset = true
      config.configure_preset = "dev"

      -- Visual Studio + targetless preset: omit --target.
      setup_fixture(config, { generator = "Visual Studio 17 2022", multiConfig = true })
      config.build_preset = "default-bp"
      config:set_build_target({ "all" })
      local captured = capture_build(function(done)
        cmake.build({}, done)
      end)
      assert.same({ "--build", "--preset", "default-bp", "--config", "Debug" }, captured.args)

      -- Visual Studio + targeted preset: explicitly pass --target ALL_BUILD to override preset targets.
      config.build_preset = "extra-bp"
      config:set_build_target({ "all" })
      captured = capture_build(function(done)
        cmake.build({}, done)
      end)
      assert.same(
        { "--build", "--preset", "extra-bp", "--target", "ALL_BUILD", "--config", "Debug" },
        captured.args
      )

      -- Xcode + targeted preset with opt.target = "all".
      setup_fixture(config, { generator = "Xcode", multiConfig = true })
      captured = capture_build(function(done)
        cmake.build({ target = "all" }, done)
      end)
      assert.same(
        { "--build", "--preset", "extra-bp", "--target", "ALL_BUILD", "--config", "Debug" },
        captured.args
      )

      -- Ninja Multi-Config + targeted preset: must pass --target all, never ALL_BUILD.
      setup_fixture(config, { generator = "Ninja Multi-Config", multiConfig = true })
      captured = capture_build(function(done)
        cmake.build({}, done)
      end)
      assert.same(
        { "--build", "--preset", "extra-bp", "--target", "all", "--config", "Debug" },
        captured.args
      )
    end
  )
end)
