describe("CMake workflow regressions", function()
  local root = vim.fn.getcwd()
  local dir
  local cmake
  local old_select
  local old_dap
  local old_build
  local old_generate

  local function await(start)
    local result
    local count = 0
    start(function(value)
      result = value
      count = count + 1
    end)
    assert.is_true(vim.wait(30000, function()
      return result ~= nil
    end, 20))
    assert.equals(1, count)
    return result
  end

  local function successful(start)
    local result = await(start)
    assert.is_true(result:is_ok(), result.message)
  end

  local function configure(options)
    successful(function(done)
      cmake.generate({ fargs = options or {} }, done)
    end)
  end

  before_each(function()
    dir = vim.fn.tempname() .. " project"
    vim.fn.mkdir(dir, "p")
    for _, name in ipairs({ "CMakeLists.txt", "inspect.c", "support.c", "broken.c" }) do
      local lines = vim.fn.readfile(root .. "/tests/fixtures/regression/" .. name)
      vim.fn.writefile(lines, dir .. "/" .. name)
    end
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    cmake = require("cmake-tools")
    old_select = vim.ui.select
    vim.ui.select = function(_, _, choose)
      choose(nil, nil)
    end
    old_dap = package.loaded.dap
    old_build = cmake.build
    old_generate = cmake.generate
    cmake.setup({
      cmake_use_preset = false,
      cmake_build_directory = dir .. "/build",
      cmake_generate_options = { "-G", "Ninja", "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON" },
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
    vim.ui.select = old_select
    package.loaded.dap = old_dap
    cmake.build = old_build
    cmake.generate = old_generate
    vim.cmd("silent! cclose")
    vim.cmd("enew!")
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
  end)

  it("builds only selected targets and forwards native build flags after CMake flags", function()
    configure()
    local config = cmake.get_config()
    config.build_target = { "inspect" }
    config.base_settings.build_options = { "--", "-j1" }
    successful(function(done)
      cmake.build({}, done)
    end)
    local info = cmake.get_model_info()
    assert.is_true(config:get_launch_target_from_info(info.inspect):is_ok())
    assert.is_false(config:get_launch_target_from_info(info.other):is_ok())
    local build_targets = cmake.get_build_targets().data.targets
    local launch_targets = cmake.get_launch_targets().data.targets
    assert.is_true(vim.tbl_contains(build_targets, "support"))
    assert.is_true(vim.tbl_contains(build_targets, "all"))
    assert.is_false(vim.tbl_contains(launch_targets, "support"))
    assert.is_false(vim.tbl_contains(launch_targets, "all"))
    local files = require("cmake-tools.file_picker").get_source_files()
    assert.is_true(vim.tbl_contains(files, "inspect.c"))
    assert.is_true(vim.tbl_contains(files, "support.c"))
  end)

  it("runs a wrapped target with its own working directory, arguments and environment", function()
    configure()
    local config = cmake.get_config()
    local cwd = dir .. "/run here"
    vim.fn.mkdir(cwd, "p")
    config.base_settings.env = { MODE = "base" }
    config.launch_target = "other"
    config.target_settings.inspect = {
      working_dir = cwd,
      args = { "two words", "second" },
      env = { MODE = "target" },
      inherit_base_environment = true,
    }
    successful(function(done)
      cmake.run({ target = "inspect", wrap_call = { "cmake", "-E", "env" } }, done)
    end)
    assert.same({ "target|two words|second" }, vim.fn.readfile(cwd .. "/observed.txt"))
    assert.equals("other", cmake.get_launch_target())
  end)

  it("clears old cache entries on bang configure and recreates the build", function()
    configure({ "-DSTALE_OPTION=old" })
    local cache = dir .. "/build/CMakeCache.txt"
    assert.is_truthy(table.concat(vim.fn.readfile(cache), "\n"):find("STALE_OPTION", 1, true))
    successful(function(done)
      cmake.generate({ bang = true, fargs = {} }, done)
    end)
    assert.is_nil(table.concat(vim.fn.readfile(cache), "\n"):find("STALE_OPTION", 1, true))
    successful(function(done)
      cmake.build({ target = "inspect" }, done)
    end)
    cmake.get_config().build_target = { "inspect" }
    successful(function(done)
      cmake.build({ bang = true }, done)
    end)
    local config = cmake.get_config()
    local artifact = config:get_launch_target_from_info(cmake.get_model_info().inspect)
    assert.is_true(artifact:is_ok(), artifact.message)
    assert.equals(1, vim.fn.filereadable(artifact.data))
  end)

  it("does not launch a debugger when a real build fails", function()
    configure()
    local launched = 0
    local result
    package.loaded.dap = {
      run = function()
        launched = launched + 1
      end,
    }
    cmake.build = function(opts, callback)
      return old_build(opts, function(value)
        callback(value)
        result = value
      end)
    end
    cmake.debug({ target = "broken" })
    assert.is_true(vim.wait(30000, function()
      return result ~= nil
    end, 20))
    assert.is_false(result:is_ok())
    assert.equals(0, launched)
  end)

  it("reports configure and build errors rather than returning success", function()
    vim.fn.writefile({ "message(FATAL_ERROR intentional_failure)" }, dir .. "/CMakeLists.txt")
    local result = await(function(done)
      cmake.generate({ fargs = {} }, done)
    end)
    assert.is_false(result:is_ok())
    result = await(function(done)
      cmake.build({ target = "inspect" }, done)
    end)
    assert.is_false(result:is_ok())
  end)

  it("ignores preset files when preset mode is disabled", function()
    vim.fn.writefile({ "not valid JSON" }, dir .. "/CMakePresets.json")
    configure()
    assert.equals(1, vim.fn.filereadable(dir .. "/build/CMakeCache.txt"))
    assert.equals(0, vim.fn.filereadable(dir .. "/compile_commands.json"))
  end)

  it("cancels a quick target picker without changing the selected target", function()
    configure()
    local config = cmake.get_config()
    config.build_target = { "inspect" }
    config.launch_target = "inspect"
    vim.ui.select = function(_, _, choose)
      choose(nil, nil)
    end
    local result = await(function(done)
      cmake.quick_build({ fargs = {} }, done)
    end)
    assert.is_false(result:is_ok())
    result = await(function(done)
      cmake.quick_run({ fargs = {} }, done)
    end)
    assert.is_false(result:is_ok())
    assert.same({ "inspect" }, cmake.get_build_target())
    assert.equals("inspect", cmake.get_launch_target())
  end)

  it("resolves the selected configuration in a real multi-config File API reply", function()
    local config = cmake.get_config()
    config.base_settings.generate_options = { "-G", "Ninja Multi-Config" }
    configure()
    config.build_type = "Debug"
    local debug = config:get_code_model_info().inspect.artifacts[1].path
    config.build_type = "Release"
    local release = config:get_code_model_info().inspect.artifacts[1].path
    assert.is_truthy(debug:find("Debug", 1, true))
    assert.is_truthy(release:find("Release", 1, true))
    assert.not_equals(debug, release)
    successful(function(done)
      cmake.build({ target = "inspect" }, done)
    end)
    local info = config:get_code_model_info().inspect
    assert.is_true(config:get_launch_target_from_info(info):is_ok())
  end)

  it("builds the synthetic all target cleanly on Ninja and Ninja Multi-Config", function()
    configure()
    vim.ui.select = function(items, _, choose)
      for index, item in ipairs(items) do
        if item == "all" then
          return choose(item, index)
        end
      end
      error("all choice missing")
    end
    successful(function(done)
      cmake.select_build_target(false, done)
    end)
    local config = cmake.get_config()
    assert.same({ "all" }, cmake.get_build_target())
    assert.is_true(config:check_build_target():is_ok())
    assert.is_nil(cmake.get_build_target_path())
    successful(function(done)
      cmake.build({}, done)
    end)
    local info = cmake.get_model_info()
    assert.is_true(config:get_launch_target_from_info(info.inspect):is_ok())
    assert.is_true(config:get_launch_target_from_info(info.other):is_ok())
    assert.is_false(config:get_launch_target_from_info(info.broken):is_ok())

    -- Ninja Multi-Config also succeeds with synthetic all and resolves default target as all.
    vim.fn.delete(config:build_directory_path(), "rf")
    config.base_settings.generate_options = { "-G", "Ninja Multi-Config" }
    configure()
    config.build_type = "Release"
    config:set_build_target({ "all" })
    assert.equals("Ninja Multi-Config", config:get_generator_name())
    assert.equals("all", config:default_build_target())
    assert.is_true(config:check_build_target():is_ok())
    successful(function(done)
      cmake.build({}, done)
    end)
    info = cmake.get_model_info()
    assert.is_true(config:get_launch_target_from_info(info.inspect):is_ok())
    assert.is_true(config:get_launch_target_from_info(info.other):is_ok())
  end)

  it("saves target-specific settings and preserves them independently of base settings", function()
    configure()
    successful(function(done)
      cmake.build({ target = "inspect" }, done)
    end)
    local config = cmake.get_config()
    cmake.target_settings({ fargs = { "inspect" } })
    local window = require("cmake-tools.window")
    assert.is_true(window.is_open())
    local settings = {
      args = { "one", "two words" },
      env = { MODE = "override" },
      inherit_base_environment = true,
    }
    local content = vim.split("return " .. vim.inspect(settings), "\n", { plain = true })
    vim.api.nvim_buf_set_lines(window.bufh, 0, -1, false, content)
    vim.cmd("write")
    window.close_menu()
    assert.same(settings, config.target_settings.inspect)
    assert.same({}, config.base_settings.env)
    assert.is_nil(config.target_settings.other)
  end)

  it("regenerates the real codemodel after saving CMakeLists", function()
    local const = require("cmake-tools.const")
    local previous = const.cmake_regenerate_on_save
    const.cmake_regenerate_on_save = true
    local ok, err = pcall(function()
      configure()
      local calls = 0
      local result
      cmake.generate = function(opt, callback)
        calls = calls + 1
        return old_generate(opt, function(value)
          result = value
          if callback then
            callback(value)
          end
        end)
      end
      vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/CMakeLists.txt"))
      vim.api.nvim_buf_set_lines(0, -1, -1, false, { "add_custom_target(regenerated)" })
      vim.cmd("write")
      assert.is_true(vim.wait(30000, function()
        return result ~= nil
      end, 20))
      assert.is_true(result:is_ok(), result.message)
      assert.equals(1, calls)
      assert.is_not_nil(cmake.get_model_info().regenerated)
    end)
    const.cmake_regenerate_on_save = previous
    assert.is_true(ok, err)
  end)

  it("opens an existing CMake cache through the public command", function()
    local config = cmake.get_config()
    config:update_build_dir(dir .. "/cache")
    vim.fn.mkdir(dir .. "/cache", "p")
    vim.fn.writefile({ "TEST:STRING=value" }, dir .. "/cache/CMakeCache.txt")
    cmake.open_cache()
    assert.equals(
      vim.fs.normalize(dir .. "/cache/CMakeCache.txt"),
      vim.fs.normalize(vim.api.nvim_buf_get_name(0))
    )
  end)

  it("executes a selected CTest and reports failure when all tests are run", function()
    configure()
    local utils = require("cmake-tools.utils")
    local run = utils.run
    local wanted = "success"
    vim.ui.select = function(items, _, choose)
      for index, item in ipairs(items) do
        if item == wanted then
          return choose(item, index)
        end
      end
      error("CTest choice missing: " .. wanted)
    end
    local ok, err = pcall(function()
      local result = await(function(done)
        utils.run = function(cmd, script, env, args, cwd, runner)
          run(cmd, script, env, args, cwd, runner, done)
        end
        cmake.run_test({})
      end)
      assert.is_true(result:is_ok(), result.message)
      wanted = "all"
      result = await(function(done)
        utils.run = function(cmd, script, env, args, cwd, runner)
          run(cmd, script, env, args, cwd, runner, done)
        end
        cmake.run_test({})
      end)
      assert.is_false(result:is_ok())
    end)
    utils.run = run
    assert.is_true(ok, err)
  end)

  it("dispatches quick debug and debug current file to the matching target", function()
    configure()
    local old = cmake.debug
    local observed
    cmake.debug = function(opt)
      observed = opt
    end
    local ok, err = pcall(function()
      cmake.quick_debug({ fargs = { "inspect", "two words" } })
      assert.equals("inspect", observed.target)
      assert.same({ "two words" }, observed.args)
      vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/inspect.c"))
      observed = nil
      cmake.debug_current_file({ fargs = { "source arg" } })
      assert.equals("inspect", observed.target)
      assert.same({ "source arg" }, observed.args)
    end)
    cmake.debug = old
    assert.is_true(ok, err)
  end)

  it("selects the correct executable when a source belongs to multiple targets", function()
    vim.fn.writefile({ "add_executable(second inspect.c)" }, dir .. "/CMakeLists.txt", "a")
    configure()
    vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/inspect.c"))
    local observed
    local previous = cmake.run
    cmake.run = function(opt)
      observed = opt.target
    end
    local ok, err = pcall(function()
      vim.ui.select = function(items, _, choose)
        for index, item in ipairs(items) do
          if item == "second (executable)" then
            return choose(item, index)
          end
        end
        error("second target missing")
      end
      cmake.run_current_file({ fargs = {} })
      assert.is_true(vim.wait(5000, function()
        return observed ~= nil
      end, 20))
      assert.equals("second", observed)
      observed = nil
      vim.ui.select = function(_, _, choose)
        choose(nil, nil)
      end
      cmake.run_current_file({ fargs = {} })
      local drained = false
      vim.schedule(function()
        drained = true
      end)
      assert.is_true(vim.wait(5000, function()
        return drained
      end, 20))
      assert.is_nil(observed)
      vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/unrelated.c"))
      cmake.run_current_file({ fargs = {} })
      assert.is_nil(observed)
    end)
    cmake.run = previous
    assert.is_true(ok, err)
  end)

  it("opens a quick build picker and does not replace the stored target", function()
    configure()
    cmake.get_config().build_target = { "other" }
    vim.ui.select = function(items, _, choose)
      for index, item in ipairs(items) do
        if item == "inspect (executable)" then
          return choose(item, index)
        end
      end
      error("inspect target missing")
    end
    successful(function(done)
      cmake.quick_build({ fargs = {} }, done)
    end)
    assert.same({ "other" }, cmake.get_build_target())
    local artifact = cmake.get_config():get_launch_target_from_info(cmake.get_model_info().inspect)
    assert.is_true(artifact:is_ok(), artifact.message)
  end)

  it("uses the requested install wrapper and installs the executable", function()
    configure()
    successful(function(done)
      cmake.build({ target = "inspect" }, done)
    end)
    successful(function(done)
      cmake.install({
        wrap_call = { "cmake", "-E", "env" },
        fargs = { "--prefix", dir .. "/wrapped install" },
      }, done)
    end)
    local binary = vim.fn.has("win32") == 1 and "inspect.exe" or "inspect"
    assert.equals(1, vim.fn.filereadable(dir .. "/wrapped install/bin/" .. binary))
  end)

  it("updates source hints via the registered cursor event", function()
    local const = require("cmake-tools.const")
    local previous = const.cmake_virtual_text_support
    const.cmake_virtual_text_support = true
    local ok, err = pcall(function()
      configure()
      cmake.register_autocmd()
      vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/inspect.c"))
      local buf = vim.api.nvim_get_current_buf()
      local config = cmake.get_config()
      config:update_targets()
      vim.api.nvim_exec_autocmds("CursorMoved", { buffer = buf })
      local hints = require("cmake-tools.hints")
      local marks = vim.api.nvim_buf_get_extmarks(buf, hints.ns_id, 0, -1, { details = true })
      assert.equals(1, #marks)
      assert.equals("executable(inspect)", marks[1][4].virt_text[1][1])
    end)
    const.cmake_virtual_text_support = previous
    assert.is_true(ok, err)
  end)
end)
