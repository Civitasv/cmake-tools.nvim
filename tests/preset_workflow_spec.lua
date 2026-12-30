describe("real preset workflow", function()
  local root = vim.fn.getcwd()
  local dir
  local cmake
  local select_before

  local function await_result(start)
    local result
    start(function(value)
      result = value
    end)
    assert.is_true(vim.wait(30000, function()
      return result ~= nil
    end, 20))
    assert.is_true(result:is_ok(), result.message)
  end

  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    for _, name in ipairs({ "CMakeLists.txt", "main.c" }) do
      local lines = vim.fn.readfile(root .. "/tests/fixtures/basic/" .. name)
      vim.fn.writefile(lines, dir .. "/" .. name)
    end
    local presets = {
      version = 4,
      include = { "base.json" },
      configurePresets = {
        { name = "dev", inherits = "base", generator = "Ninja" },
        {
          name = "disabled",
          inherits = "base",
          condition = { type = "const", value = false },
        },
      },
      buildPresets = {
        { name = "build-dev", configurePreset = "dev", targets = { "app" } },
      },
      testPresets = {
        { name = "test-dev", configurePreset = "dev" },
      },
    }
    local base = {
      version = 4,
      configurePresets = {
        {
          name = "base",
          hidden = true,
          binaryDir = "${sourceDir}/out/${presetName}",
          cacheVariables = { CMAKE_BUILD_TYPE = "Debug" },
        },
      },
    }
    vim.fn.writefile({ vim.json.encode(presets) }, dir .. "/CMakePresets.json")
    vim.fn.writefile({ vim.json.encode(base) }, dir .. "/base.json")
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    cmake = require("cmake-tools")
    select_before = vim.ui.select
    cmake.setup({
      cmake_use_preset = true,
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_compile_commands_options = { action = "none" },
      cmake_executor = { name = "quickfix", opts = { show = "only_on_error" } },
      cmake_runner = { name = "quickfix", opts = { show = "only_on_error" } },
      cmake_notifications = { runner = { enabled = false }, executor = { enabled = false } },
    })
  end)

  after_each(function()
    vim.ui.select = select_before
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
  end)

  it("selects visible presets and builds and discovers tests with real CMake", function()
    local presets = require("cmake-tools.presets"):parse(dir)
    assert.same({ "dev" }, presets:get_configure_preset_names())
    assert.equals("Debug", presets:get_configure_preset("dev"):get_build_type())
    local choice = "dev"
    vim.ui.select = function(items, _, choose)
      for index, item in ipairs(items) do
        if item == choice then
          return choose(item, index)
        end
      end
      error("Preset missing: " .. choice)
    end
    await_result(cmake.select_configure_preset)
    choice = "build-dev"
    await_result(cmake.select_build_preset)
    choice = "test-dev"
    await_result(cmake.select_test_preset)
    await_result(function(done)
      cmake.generate({ fargs = {} }, done)
    end)
    await_result(function(done)
      cmake.build({}, done)
    end)
    assert.equals("dev", cmake.get_configure_preset())
    assert.equals("build-dev", cmake.get_build_preset())
    assert.equals("test-dev", cmake.get_test_preset())
    local config = cmake.get_config()
    config.launch_target = "app"
    assert.is_true(config:get_launch_target():is_ok())
    local tests
    require("cmake-tools.test.ctest").list_all_tests(
      config:build_directory_path(),
      "test-dev",
      function(value)
        tests = value
      end
    )
    assert.is_true(vim.wait(30000, function()
      return tests ~= nil
    end, 20))
    assert.equals("app_runs", tests[1].name)
  end)
  it("builds with a configure preset and no explicit build preset", function()
    local presets = {
      version = 3,
      configurePresets = {
        { name = "dev", generator = "Ninja", binaryDir = "${sourceDir}/out/dev" },
      },
    }
    vim.fn.writefile({ vim.json.encode(presets) }, dir .. "/CMakePresets.json")
    vim.ui.select = function(items, opts, choose)
      local wanted = opts.prompt:find("configure", 1, true) and "dev" or "None"
      for index, item in ipairs(items) do
        if item == wanted then
          return choose(item, index)
        end
      end
      error("Preset missing: " .. wanted)
    end
    await_result(function(done)
      cmake.build({ target = "app" }, done)
    end)
    local config = cmake.get_config()
    config.launch_target = "app"
    assert.is_true(config:get_launch_target():is_ok())
  end)

  it("switches the associated configure preset when selecting a different build preset", function()
    local data = {
      version = 3,
      configurePresets = {
        { name = "one", generator = "Ninja", binaryDir = "${sourceDir}/one" },
        { name = "two", generator = "Ninja", binaryDir = "${sourceDir}/two" },
      },
      buildPresets = {
        { name = "build-one", configurePreset = "one" },
        { name = "build-two", configurePreset = "two" },
      },
    }
    vim.fn.writefile({ vim.json.encode(data) }, dir .. "/CMakePresets.json")
    cmake.get_config().configure_preset = "one"
    vim.ui.select = function(items, _, choose)
      for index, item in ipairs(items) do
        if item == "build-two" then
          return choose(item, index)
        end
      end
      error("missing build preset")
    end
    await_result(cmake.select_build_preset)
    assert.equals("build-two", cmake.get_build_preset())
    assert.equals("two", cmake.get_configure_preset())
  end)

  it("queries the in-source model and runs once when binaryDir is omitted", function()
    vim.fn.writefile({
      vim.json.encode({
        version = 3,
        configurePresets = { { name = "here", generator = "Ninja" } },
      }),
    }, "CMakePresets.json")
    vim.fn.writefile({
      'file(APPEND passes "pass\\n")',
      "file(STRINGS passes runs)",
      "list(LENGTH runs n)",
      "if(n GREATER 1)",
      'message(FATAL_ERROR "repeated configure")',
      "endif()",
    }, "CMakeLists.txt", "a")
    local cfg = cmake.get_config()
    cfg.configure_preset = "here"
    cfg.launch_target = "app"
    cfg.build_preset = "None"
    await_result(function(done)
      cmake.run({}, done)
    end)
    assert.same({ "pass" }, vim.fn.readfile("passes"))
    assert.equals(vim.fs.normalize(dir), vim.fs.normalize(cfg:build_directory_path()))
  end)

  it("forwards target flags to presets with no default targets", function()
    vim.fn.writefile({
      vim.json.encode({
        version = 3,
        configurePresets = { { name = "dev", generator = "Ninja", binaryDir = "out" } },
        buildPresets = { { name = "b", configurePreset = "dev" } },
      }),
    }, "CMakePresets.json")
    local cfg = cmake.get_config()
    cfg.configure_preset = "dev"
    cfg.build_preset = "b"
    local result
    cmake.build({ fargs = { "--target", "does-not-exist", "--", "-v" } }, function(r)
      result = r
    end)
    assert.is_true(vim.wait(30000, function()
      return result ~= nil
    end))
    assert.is_false(result:is_ok())
    assert.is_truthy(result.message:find("--config Debug --target does-not-exist -- -v", 1, true))
  end)

  it("reports an unavailable hidden configure preset", function()
    cmake.get_config().configure_preset = "base"
    local results = {}
    cmake.generate({}, function(r)
      table.insert(results, r)
    end)
    assert.equals(1, #results)
    assert.equals(require("cmake-tools.types").NOT_SELECT_PRESET, results[1].code)
  end)

  it("updates build_type immediately when selecting a build preset", function()
    local data = {
      version = 3,
      configurePresets = {
        {
          name = "base",
          hidden = true,
          generator = "Ninja Multi-Config",
          binaryDir = "${sourceDir}/out/multi",
        },
        { name = "multi", inherits = "base" },
        {
          name = "single",
          generator = "Ninja",
          binaryDir = "${sourceDir}/out/single",
          cacheVariables = { CMAKE_BUILD_TYPE = "RelWithDebInfo" },
        },
      },
      buildPresets = {
        { name = "debug", configurePreset = "multi", configuration = "Debug" },
        { name = "release", configurePreset = "multi", configuration = "Release" },
      },
    }
    vim.fn.writefile({ vim.json.encode(data) }, dir .. "/CMakePresets.json")

    local choice = "release"
    vim.ui.select = function(items, _, choose)
      for index, item in ipairs(items) do
        if item == choice then
          return choose(item, index)
        end
      end
      error("missing preset: " .. choice)
    end

    await_result(cmake.select_build_preset)
    assert.equals("multi", cmake.get_configure_preset())
    assert.equals("release", cmake.get_build_preset())
    assert.equals("Release", cmake.get_build_type())

    choice = "debug"
    await_result(cmake.select_build_preset)
    assert.equals("Debug", cmake.get_build_type())

    choice = "release"
    await_result(cmake.select_build_preset)
    assert.equals("Release", cmake.get_build_type())

    choice = "None"
    await_result(cmake.select_build_preset)
    assert.equals("Debug", cmake.get_build_type())

    choice = "single"
    await_result(cmake.select_configure_preset)
    assert.equals("RelWithDebInfo", cmake.get_build_type())
  end)

  it("builds and runs the Release binary with inherited Ninja Multi-Config preset", function()
    vim.fn.writefile({
      "cmake_minimum_required(VERSION 3.15)",
      "project(multi_config_fixture LANGUAGES C)",
      "add_executable(app main.c)",
      "target_compile_definitions(app PRIVATE",
      '  $<$<CONFIG:Debug>:BUILD_MODE="Debug">',
      '  $<$<CONFIG:Release>:BUILD_MODE="Release">',
      ")",
    }, dir .. "/CMakeLists.txt")
    vim.fn.writefile({
      "#include <stdio.h>",
      "int main(int argc, char **argv) {",
      "  if (argc > 1) {",
      '    FILE *fp = fopen(argv[1], "w");',
      "    if (!fp) return 1;",
      "    fputs(BUILD_MODE, fp);",
      "    fclose(fp);",
      "  }",
      "  return 0;",
      "}",
    }, dir .. "/main.c")
    vim.fn.writefile({
      vim.json.encode({
        version = 3,
        configurePresets = {
          {
            name = "base",
            hidden = true,
            generator = "Ninja Multi-Config",
            binaryDir = "${sourceDir}/out/${presetName}",
          },
          { name = "multi", inherits = "base" },
        },
        buildPresets = {
          { name = "debug", configurePreset = "multi", configuration = "Debug" },
          { name = "release", configurePreset = "multi", configuration = "Release" },
        },
      }),
    }, dir .. "/CMakePresets.json")

    local choice = "multi"
    vim.ui.select = function(items, _, choose)
      for index, item in ipairs(items) do
        if item == choice then
          return choose(item, index)
        end
      end
      error("missing preset: " .. choice)
    end

    await_result(cmake.select_configure_preset)
    await_result(function(done)
      cmake.generate({ fargs = {} }, done)
    end)

    choice = "debug"
    await_result(cmake.select_build_preset)
    assert.equals("Debug", cmake.get_build_type())
    await_result(function(done)
      cmake.build({ target = "app" }, done)
    end)
    local debug_marker = dir .. "/mode_debug.txt"
    await_result(function(done)
      cmake.run({ target = "app", args = { debug_marker } }, done)
    end)
    assert.same({ "Debug" }, vim.fn.readfile(debug_marker))

    choice = "release"
    await_result(cmake.select_build_preset)
    assert.equals("Release", cmake.get_build_type())
    await_result(function(done)
      cmake.build({ target = "app" }, done)
    end)
    local config = cmake.get_config()
    config.launch_target = "app"
    local launch = config:get_launch_target()
    assert.is_true(launch:is_ok(), launch.message)
    assert.is_truthy(vim.fs.normalize(launch.data):find("/Release/", 1, true))

    local release_marker = dir .. "/mode_release.txt"
    await_result(function(done)
      cmake.run({ target = "app", args = { release_marker } }, done)
    end)
    assert.same({ "Release" }, vim.fn.readfile(release_marker))
  end)
end)
