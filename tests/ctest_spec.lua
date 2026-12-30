describe("CTest extra arguments execution", function()
  local root = vim.fn.getcwd()
  local const = require("cmake-tools.const")
  local Config = require("cmake-tools.config")
  local ctest = require("cmake-tools.test.ctest")
  local utils = require("cmake-tools.utils")

  local run_before
  local select_before
  local observed_calls
  local temp_dirs

  local function new_temp_dir()
    local dir = vim.fn.tempname() .. " project"
    vim.fn.mkdir(dir, "p")
    table.insert(temp_dirs, dir)
    return dir
  end

  local function await_ok(start)
    local result
    start(function(value)
      result = value
    end)
    assert.is_true(
      vim.wait(30000, function()
        return result ~= nil
      end, 20),
      "CMake callback timed out"
    )
    assert.is_true(result:is_ok(), result.message)
    return result
  end

  before_each(function()
    run_before = utils.run
    select_before = vim.ui.select
    observed_calls = {}
    temp_dirs = {}
    const.setup({})
  end)

  after_each(function()
    utils.run = run_before
    vim.ui.select = select_before
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    for _, dir in ipairs(temp_dirs) do
      vim.fn.delete(dir, "rf")
    end
  end)

  it("places ctest_extra_args before command-line fargs and preserves arg boundaries", function()
    utils.run = function(cmd, script, env, args, cwd, runner, callback)
      table.insert(observed_calls, {
        cmd = cmd,
        script = script,
        env = env,
        args = args,
        cwd = cwd,
        runner = runner,
        callback = callback,
      })
    end

    local local_const = vim.deepcopy(const)
    local_const.ctest_extra_args = { "--output-on-failure", "-j", "6" }
    local config = Config:new(local_const)
    local cb = function() end

    ctest.run("ctest", { FOO = "bar" }, config, {
      build_dir = "build_dir",
      test_name = "test_name",
      args = "-j 2 --stop-on-failure",
      fargs = { "-j", "2", "--stop-on-failure" },
    }, cb)

    assert.equals(1, #observed_calls)
    assert.equals("ctest", observed_calls[1].cmd)
    assert.same({ FOO = "bar" }, observed_calls[1].env)
    assert.same({
      "--test-dir",
      "build_dir",
      "-R",
      "test_name",
      "--output-on-failure",
      "-j",
      "6",
      "-j",
      "2",
      "--stop-on-failure",
    }, observed_calls[1].args)
    assert.equals(cb, observed_calls[1].callback)
    assert.same({ "--output-on-failure", "-j", "6" }, config.base_settings.ctest_extra_args)
  end)

  it("places ctest_extra_args before opt.args for table and string inputs", function()
    utils.run = function(_, _, _, args)
      table.insert(observed_calls, args)
    end

    local local_const = vim.deepcopy(const)
    local_const.ctest_extra_args = { "--output-on-failure" }
    local config = Config:new(local_const)

    ctest.run("ctest", {}, config, {
      build_dir = "build_dir",
      test_name = "unit_a",
      args = { "-V", "--rerun-failed" },
    })

    ctest.run("ctest", {}, config, {
      preset = "dev",
      label = "smoke",
      args = "--stop-on-failure",
    })

    assert.same({
      { "--test-dir", "build_dir", "-R", "unit_a", "--output-on-failure", "-V", "--rerun-failed" },
      { "--preset", "dev", "-L", "smoke", "--output-on-failure", "--stop-on-failure" },
    }, observed_calls)
  end)

  it("skips ctest_extra_args safely when empty or nil and injects no empty args", function()
    utils.run = function(_, _, _, args)
      table.insert(observed_calls, args)
    end

    -- Default empty ctest_extra_args with vim command no-arg opt shape (args = "", fargs = {})
    local config_empty = Config:new(const)
    ctest.run("ctest", {}, config_empty, {
      build_dir = "build_dir",
      test_name = "test_name",
      args = "",
      fargs = {},
    })

    -- Nil ctest_extra_args inside base_settings
    local config_nil_field = Config:new(const)
    config_nil_field.base_settings.ctest_extra_args = nil
    ctest.run("ctest", {}, config_nil_field, {
      preset = "dev",
      args = "",
      fargs = {},
    })

    -- Minimal config without base_settings
    local config_minimal = {
      cwd = vim.fn.getcwd(),
      env_script = "",
      runner = { name = "quickfix", opts = {} },
    }
    ctest.run("ctest", {}, config_minimal, {
      build_dir = "build_dir",
      args = "",
      fargs = {},
    })

    assert.same({
      { "--test-dir", "build_dir", "-R", "test_name" },
      { "--preset", "dev" },
      { "--test-dir", "build_dir" },
    }, observed_calls)
  end)

  it("applies ctest_extra_args across CMakeRunTest paths in a real CMake project", function()
    for _, tool in ipairs({ "cmake", "ctest", "ninja" }) do
      assert.equals(1, vim.fn.executable(tool), tool .. " is required")
    end

    local dir = new_temp_dir()
    for _, name in ipairs({ "CMakeLists.txt", "main.c" }) do
      vim.fn.writefile(
        vim.fn.readfile(root .. "/tests/fixtures/basic/" .. name),
        dir .. "/" .. name
      )
    end
    vim.cmd("cd " .. vim.fn.fnameescape(dir))

    local cmake = require("cmake-tools")
    cmake.setup({
      cmake_use_preset = false,
      cmake_build_directory = dir .. "/build",
      cmake_generate_options = { "-G", "Ninja", "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON" },
      cmake_compile_commands_options = { action = "none" },
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      ctest_show_labels = true,
      ctest_extra_args = { "--output-on-failure", "-j", "2" },
      cmake_executor = { name = "quickfix", opts = { show = "only_on_error" } },
      cmake_runner = { name = "quickfix", opts = { show = "only_on_error" } },
      cmake_notifications = { runner = { enabled = false }, executor = { enabled = false } },
    })

    await_ok(function(done)
      cmake.build({ target = "app" }, done)
    end)

    local config = cmake.get_config()
    local build_dir = config:build_directory_path()

    local function pick(matcher)
      vim.ui.select = function(items, _, choose)
        for index, item in ipairs(items) do
          if matcher(item) then
            return choose(item, index)
          end
        end
        error("Expected CTest picker item not found in " .. vim.inspect(items))
      end
    end

    local function run_and_capture(opt)
      local captured
      utils.run = function(cmd, script, env, args, cwd, runner, callback)
        captured = args
        run_before(cmd, script, env, args, cwd, runner, callback)
      end
      await_ok(function(done)
        cmake.run_test(opt, done)
      end)
      utils.run = run_before
      return captured
    end

    -- 1. Single test with default ctest_extra_args and no CLI args (user-command opt shape)
    pick(function(item)
      return item == "app_runs"
    end)
    assert.same(
      { "--test-dir", build_dir, "-R", "app_runs", "--output-on-failure", "-j", "2" },
      run_and_capture({ args = "", fargs = {} })
    )

    -- 2. All tests with CLI fargs overriding/extending ctest_extra_args
    pick(function(item)
      return item == "all"
    end)
    assert.same(
      { "--test-dir", build_dir, "--output-on-failure", "-j", "2", "-j", "1", "-V" },
      run_and_capture({ args = "-j 1 -V", fargs = { "-j", "1", "-V" } })
    )

    -- 3. Label selection with ctest_extra_args
    pick(function(item)
      return item:find("[label] smoke", 1, true) ~= nil
    end)
    assert.same(
      { "--test-dir", build_dir, "-L", "smoke", "--output-on-failure", "-j", "2" },
      run_and_capture({ args = "", fargs = {} })
    )

    -- 4. Empty ctest_extra_args injects no extra or empty arguments
    config.base_settings.ctest_extra_args = {}
    pick(function(item)
      return item == "app_runs"
    end)
    assert.same(
      { "--test-dir", build_dir, "-R", "app_runs" },
      run_and_capture({ args = "", fargs = {} })
    )

    -- 5. Real :CMakeRunTest user command without and with CLI arguments
    vim.cmd("runtime plugin/cmake-tools.lua")
    config.base_settings.ctest_extra_args = { "--output-on-failure", "-j", "2" }
    pick(function(item)
      return item == "app_runs"
    end)
    local cmd_captured
    local cmd_result
    utils.run = function(cmd, script, env, args, cwd, runner)
      cmd_captured = args
      run_before(cmd, script, env, args, cwd, runner, function(res)
        cmd_result = res
      end)
    end
    vim.cmd("CMakeRunTest")
    assert.is_true(
      vim.wait(30000, function()
        return cmd_result ~= nil
      end, 20),
      ":CMakeRunTest timed out"
    )
    utils.run = run_before
    assert.is_true(cmd_result:is_ok(), cmd_result.message)
    assert.same(
      { "--test-dir", build_dir, "-R", "app_runs", "--output-on-failure", "-j", "2" },
      cmd_captured
    )

    cmd_captured = nil
    cmd_result = nil
    utils.run = function(cmd, script, env, args, cwd, runner)
      cmd_captured = args
      run_before(cmd, script, env, args, cwd, runner, function(res)
        cmd_result = res
      end)
    end
    vim.cmd("CMakeRunTest -j 1 -V")
    assert.is_true(
      vim.wait(30000, function()
        return cmd_result ~= nil
      end, 20),
      ":CMakeRunTest with args timed out"
    )
    utils.run = run_before
    assert.is_true(cmd_result:is_ok(), cmd_result.message)
    assert.same({
      "--test-dir",
      build_dir,
      "-R",
      "app_runs",
      "--output-on-failure",
      "-j",
      "2",
      "-j",
      "1",
      "-V",
    }, cmd_captured)

    -- 6. Test preset path with ctest_extra_args and CLI fargs
    local presets = {
      version = 4,
      configurePresets = {
        {
          name = "dev",
          generator = "Ninja",
          binaryDir = "${sourceDir}/out/dev",
        },
      },
      buildPresets = {
        { name = "build-dev", configurePreset = "dev", targets = { "app" } },
      },
      testPresets = {
        { name = "test-dev", configurePreset = "dev" },
      },
    }
    vim.fn.writefile({ vim.json.encode(presets) }, dir .. "/CMakePresets.json")
    cmake.setup({
      cmake_use_preset = true,
      cmake_compile_commands_options = { action = "none" },
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      ctest_extra_args = { "--output-on-failure", "-j", "2" },
      cmake_executor = { name = "quickfix", opts = { show = "only_on_error" } },
      cmake_runner = { name = "quickfix", opts = { show = "only_on_error" } },
      cmake_notifications = { runner = { enabled = false }, executor = { enabled = false } },
    })

    local preset_config = cmake.get_config()
    preset_config.configure_preset = "dev"
    preset_config.build_preset = "build-dev"
    preset_config.test_preset = "test-dev"
    await_ok(function(done)
      cmake.generate({ fargs = {} }, done)
    end)
    await_ok(function(done)
      cmake.build({}, done)
    end)

    pick(function(item)
      return item == "app_runs"
    end)
    assert.same(
      { "--preset", "test-dev", "-R", "app_runs", "--output-on-failure", "-j", "2", "-V" },
      run_and_capture({ args = "-V", fargs = { "-V" } })
    )
  end)
end)
