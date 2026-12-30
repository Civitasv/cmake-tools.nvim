describe("CMake core behavior", function()
  local dir

  before_each(function()
    dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
  end)

  after_each(function()
    vim.fn.delete(dir, "rf")
  end)

  it("distinguishes successful and failed results", function()
    local Result = require("cmake-tools.result")
    local Types = require("cmake-tools.types")
    local ok = Result:new(Types.SUCCESS, { value = 42 })
    local err = Result:new_error(Types.NOT_CONFIGURED, "configure first")
    assert.is_true(ok:is_ok())
    assert.equals(42, ok.data.value)
    assert.is_false(err:is_ok())
    assert.equals("configure first", err.message)
  end)

  it("preserves argument boundaries when wrapping a command", function()
    local utils = require("cmake-tools.utils")
    local args = { "--build", "a path" }
    local cmd, wrapped = utils.apply_wrap_call({ "wrapper", "--flag" }, "cmake", args)
    assert.equals("wrapper", cmd)
    assert.same({ "--flag", "cmake", "--build", "a path" }, wrapped)
    assert.same({ "--build", "a path" }, args)
  end)

  it("discovers a CMake project only when CMakeLists exists", function()
    local utils = require("cmake-tools.utils")
    assert.is_false(utils.get_cmake_configuration(dir):is_ok())
    vim.fn.writefile({ "cmake_minimum_required(VERSION 3.15)" }, dir .. "/CMakeLists.txt")
    assert.is_true(utils.get_cmake_configuration(dir):is_ok())
  end)

  it("copies compilation database contents and creates parent directories", function()
    local utils = require("cmake-tools.utils")
    local source = dir .. "/compile_commands.json"
    local target = dir .. "/nested/compile_commands.json"
    vim.fn.writefile({ "[]" }, source)
    utils.copyfile(source, target)
    assert.same({ "[]" }, vim.fn.readfile(target))
  end)

  it("inherits build environment and applies target overrides", function()
    local environment = require("cmake-tools.environment")
    local config = {
      base_settings = { env = { COMMON = "base", KEEP = "yes" } },
      target_settings = {
        app = { inherit_base_environment = true, env = { COMMON = "app" } },
        isolated = { inherit_base_environment = false, env = { ONLY = "target" } },
      },
    }
    assert.same({ COMMON = "base", KEEP = "yes" }, environment.get_build_environment(config))
    assert.same({ COMMON = "app", KEEP = "yes" }, environment.get_run_environment(config, "app"))
    assert.same({ ONLY = "target" }, environment.get_run_environment(config, "isolated"))
    assert.same({ COMMON = "base", KEEP = "yes" }, environment.get_run_environment(config, "other"))
  end)

  it("provides default variants and identifies debuggable configurations", function()
    local variants = require("cmake-tools.variants")
    local defaults, choices = variants.get({}, dir)
    assert.same({ "Debug" }, defaults.val)
    assert.equals(4, #choices)
    assert.is_true(variants.debuggable("Debug", dir))
    assert.is_true(variants.debuggable("RelWithDebInfo", dir))
    assert.is_false(variants.debuggable("Release", dir))
    assert.same({ "-D", "CMAKE_BUILD_TYPE:STRING=Release" }, variants.build_arglist("Release", dir))
  end)

  it("selects a local kit and constructs compiler arguments", function()
    local kits = require("cmake-tools.kits")
    vim.fn.writefile({
      '[{"name":"local","compilers":{"C":"cc"},"cmakeSettings":{"FEATURE":true}}]',
    }, dir .. "/CMakeKits.json")
    assert.same({ "local" }, kits.get(dir .. "/missing.json", dir))
    local opts = kits.build_env_and_args("local", false, dir)
    table.sort(opts.args)
    assert.same({ "-DCMAKE_C_COMPILER:FILEPATH=cc", "-DFEATURE:BOOL=TRUE" }, opts.args)
  end)

  it("normalizes build preset target lists and configuration", function()
    local BuildPreset = require("cmake-tools.build_preset")
    local preset = BuildPreset:new(dir, { targets = "app", configuration = "Release" })
    assert.same({ "app" }, preset:get_build_target())
    assert.equals("Release", preset:get_build_type())
    assert.is_true(preset:is_valid())
    assert.same({ "a", "b" }, BuildPreset:new(dir, { targets = { "a", "b" } }):get_build_target())
  end)

  it("counts and sorts CTest labels", function()
    local ctest = require("cmake-tools.test.ctest")
    assert.same(
      {
        { label = "fast", count = 2 },
        { label = "unit", count = 1 },
      },
      ctest.get_all_labels({
        { name = "a", labels = { "unit", "fast" } },
        { name = "b", labels = { "fast" } },
      })
    )
  end)

  it("restores explicitly saved session selections", function()
    local session = require("cmake-tools.session")
    local const = require("cmake-tools.const")
    local Config = require("cmake-tools.config")
    local config = Config:new(const)
    config.cwd = dir
    local saved = {
      build_type = "Release",
      build_target = { "app" },
      launch_target = "app",
      build_directory = dir .. "/build",
      base_settings = { build_dir = dir .. "/build" },
    }
    local restored = session.update(config, saved)
    assert.equals("Release", restored.build_type)
    assert.same({ "app" }, restored.build_target)
    assert.equals("app", restored.launch_target)
    assert.equals(
      vim.fs.normalize(dir .. "/build"),
      vim.fs.normalize(restored:build_directory_path())
    )
  end)

  it("round trips project selections through persisted session data", function()
    local session = require("cmake-tools.session")
    local const = require("cmake-tools.const")
    local Config = require("cmake-tools.config")
    session.setup(const)
    local config = Config:new(const)
    config.cwd = dir
    config.build_type = "Debug"
    config.build_target = { "app" }
    config.launch_target = "app"
    config.target_settings.app = { args = { "argument" }, env = { MODE = "test" } }
    config:update_build_dir(dir .. "/build", dir .. "/build")
    session.save(dir, config)
    local loaded = session.load(dir)
    assert.equals("Debug", loaded.build_type)
    assert.same({ "app" }, loaded.build_target)
    assert.equals("app", loaded.launch_target)
    assert.same(config.target_settings, loaded.target_settings)
    local restored = session.update(Config:new(const), loaded)
    assert.equals(
      vim.fs.normalize(dir .. "/build"),
      vim.fs.normalize(restored:build_directory_path())
    )
  end)

  it("preserves per-project settings overrides while retaining new setup defaults", function()
    local session = require("cmake-tools.session")
    local Config = require("cmake-tools.config")
    local const = require("cmake-tools.const")
    session.setup(const)
    local config = Config:new(const)
    config.cwd = dir
    config.base_settings.env = { MODE = "local" }
    config.base_settings.generate_options = { "-DLOCAL=1" }
    session.save(dir, config)
    local defaults = Config:new(const)
    defaults.base_settings.env = { NEW = "default" }
    defaults.base_settings.build_options = { "--parallel", "3" }
    local result = session.update(defaults, session.load(dir))
    assert.same({ MODE = "local", NEW = "default" }, result.base_settings.env)
    assert.same({ "-DLOCAL=1" }, result:generate_options())
    assert.same({ "--parallel", "3" }, result:build_options())
  end)

  it("provides native Path operations compatible with build directory and preset macros", function()
    local Path = require("cmake-tools.fs_path")
    local base = Path:new(dir)
    assert.equals(vim.fs.normalize(dir), vim.fs.normalize(tostring(base)))
    local sub = base / "nested"
    assert.is_true(sub:mkdir({ parents = true }))
    assert.is_true(sub:is_dir())
    assert.is_true(sub:exists())
    assert.equals(vim.fs.normalize(dir), vim.fs.normalize(sub:parent().filename))

    local file = sub / "sample.txt"
    assert.is_true(file:touch())
    assert.is_true(file:is_file())
    vim.fn.writefile({ "hello" }, file.filename)
    assert.is_truthy(file:read():find("hello", 1, true))
    assert.equals(file.filename .. "/extra", file .. "/extra")
    assert.is_true(file:rm() ~= nil)
    assert.is_false(file:exists())

    local macro = Path:new("out/${variant:buildType}/../Debug")
    assert.is_false(macro:is_absolute())
    local abs = macro:absolute()
    assert.is_truthy(abs:find("Debug", 1, true))
    assert.is_nil(abs:find("${variant:buildType}", 1, true))

    local joined = base:joinpath("out", "Debug")
    assert.equals(vim.fs.normalize(dir .. "/out/Debug"), vim.fs.normalize(joined.filename))
    assert.equals("out" .. Path.sep .. "Debug", joined:make_relative(dir))
    assert.equals(".", base:make_relative(dir))
    assert.equals(
      Path:new(dir):parent():joinpath("sibling").filename,
      Path:new(dir):parent():joinpath("sibling"):make_relative(dir)
    )
    assert.equals("out" .. Path.sep .. "Debug", joined:normalize(dir))
    assert.equals(
      vim.fs.normalize(Path:new(dir):parent():joinpath("outside").filename),
      vim.fs.normalize(Path:new(dir):parent():joinpath("outside"):normalize(dir))
    )
    assert.is_truthy(Path:new("~"):expand() ~= "")
  end)

  it("runs native async jobs with line-buffered output, env, cwd and stop", function()
    local Job = require("cmake-tools.job")
    local script = dir .. "/job_probe.cmake"
    vim.fn.writefile({
      'message(STATUS "OUT:$ENV{JOB_MODE}")',
      'file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/cwd.txt" "ok")',
    }, script)
    local out = {}
    local exit_code
    Job.start({
      command = "cmake",
      args = { "-P", script },
      cwd = dir,
      env = { JOB_MODE = "native" },
      on_stdout = function(_, line)
        if line then
          table.insert(out, line)
        end
      end,
      on_exit = function(_, code)
        exit_code = code
      end,
    })
    assert.is_true(vim.wait(10000, function()
      return exit_code ~= nil
    end, 20))
    assert.equals(0, exit_code)
    assert.same({ "ok" }, vim.fn.readfile(dir .. "/cwd.txt"))
    assert.is_true(vim.tbl_contains(out, "-- OUT:native"))

    local stopped_code
    local handle = Job.start({
      command = "cmake",
      args = { "-E", "sleep", "20" },
      cwd = dir,
      on_exit = function(_, code)
        stopped_code = code
      end,
    })
    assert.is_false(handle.is_shutdown)
    handle:stop()
    assert.is_true(vim.wait(5000, function()
      return stopped_code ~= nil
    end, 20))
    assert.is_true(handle.is_shutdown)
  end)

  it("builds shell commands cleanly across shell helper utilities", function()
    local shell = require("cmake-tools.shell")
    local cmd = shell.build_shell_command("cmake", "export A=1", { MODE = "two words" }, {
      "--build",
      "a path",
    }, "/tmp/work dir")
    assert.is_truthy(cmd:find('"/tmp/work dir"', 1, true))
    assert.is_truthy(cmd:find("export A=1 &&", 1, true))
    assert.is_truthy(cmd:find('"a path"', 1, true))
    if vim.fn.has("win32") == 0 then
      assert.is_truthy(cmd:find('MODE="two words"', 1, true))
    end
  end)

  it("preserves Path mutations and file helpers from the v1 build directory", function()
    local Path = require("cmake-tools.fs_path")
    local home = Path:new(vim.uv.os_homedir())
    local src = home:joinpath("src")
    local outside = home:joinpath("other", "out")
    assert.equals(outside.filename, outside:make_relative(src.filename))
    assert.equals("~" .. Path.sep .. "other" .. Path.sep .. "out", outside:normalize(src.filename))
    assert.equals(outside.filename, outside:joinpath("cache"):parent().filename)
    assert.equals("~" .. Path.sep .. "other" .. Path.sep .. "out", outside.filename)
    local inside = src:joinpath("out")
    assert.equals("out", inside:make_relative(src.filename))
    assert.equals("out", inside.filename)
    local file = Path:new(dir, "text")
    file:write("a\r\n", "w")
    file:write("b\n", "a")
    assert.same({ "a", "b", "" }, file:readlines())
    assert.equals(Path:new(dir).filename, file:parents()[1])
  end)
end)
