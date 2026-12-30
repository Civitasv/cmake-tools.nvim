describe("real CMake project workflow", function()
  local root = vim.fn.getcwd()
  local dir
  local cmake
  local select_before
  local run_before
  local dap_before
  local telescope_before
  local picker_before
  local build_before
  local launch_before

  local function await_result(start)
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
    for _, tool in ipairs({ "cmake", "ctest", "ninja" }) do
      assert.equals(1, vim.fn.executable(tool), tool .. " is required")
    end
    dir = vim.fn.tempname() .. " project"
    vim.fn.mkdir(dir, "p")
    for _, name in ipairs({ "CMakeLists.txt", "main.c" }) do
      vim.fn.writefile(
        vim.fn.readfile(root .. "/tests/fixtures/basic/" .. name),
        dir .. "/" .. name
      )
    end
    vim.cmd("cd " .. vim.fn.fnameescape(dir))
    cmake = require("cmake-tools")
    select_before = vim.ui.select
    vim.ui.select = function(_, _, choose)
      choose(nil, nil)
    end
    run_before = require("cmake-tools.utils").run
    dap_before = package.loaded.dap
    telescope_before = package.loaded.telescope
    picker_before = require("cmake-tools.file_picker").show_target_files
    build_before = cmake.build
    launch_before = cmake.run
    cmake.setup({
      cmake_use_preset = false,
      cmake_build_directory = dir .. "/build",
      cmake_generate_options = { "-G", "Ninja", "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON" },
      cmake_compile_commands_options = { action = "copy", target = dir },
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_executor = { name = "quickfix", opts = { show = "only_on_error" } },
      cmake_runner = { name = "quickfix", opts = { show = "only_on_error" } },
      cmake_notifications = { runner = { enabled = false }, executor = { enabled = false } },
    })
  end)

  after_each(function()
    vim.ui.select = select_before
    require("cmake-tools.utils").run = run_before
    package.loaded.dap = dap_before
    package.loaded.telescope = telescope_before
    require("cmake-tools.file_picker").show_target_files = picker_before
    cmake.build = build_before
    cmake.run = launch_before
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
  end)

  it("configures on first build, discovers targets, runs, tests, installs and cleans", function()
    await_result(function(done)
      cmake.build({ target = "app" }, done)
    end)
    assert.equals(1, vim.fn.filereadable(dir .. "/build/CMakeCache.txt"))
    assert.equals(1, vim.fn.filereadable(dir .. "/compile_commands.json"))
    local model = cmake.get_model_info()
    assert.equals("EXECUTABLE", model.app.type)
    assert.is_not_nil(model.app.sources[1])
    local config = cmake.get_config()
    config.launch_target = "app"
    local artifact = config:get_launch_target()
    assert.is_true(artifact:is_ok(), artifact.message)
    assert.equals(1, vim.fn.filereadable(artifact.data))

    await_result(function(done)
      cmake.run({ target = "app" }, done)
    end)
    local tests
    require("cmake-tools.test.ctest").list_all_tests(
      config:build_directory_path(),
      nil,
      function(value)
        tests = value
      end
    )
    assert.is_true(
      vim.wait(30000, function()
        return tests ~= nil
      end, 20),
      "CTest discovery timed out"
    )
    assert.equals("app_runs", tests[1].name)
    table.sort(tests[1].labels)
    assert.same({ "smoke", "unit" }, tests[1].labels)

    config.base_settings.ctest_show_labels = true
    local run_args
    local utils = require("cmake-tools.utils")
    vim.ui.select = function(items, _, choose)
      for index, item in ipairs(items) do
        if item:find("[label] smoke", 1, true) then
          return choose(item, index)
        end
      end
      error("CTest label missing from picker")
    end
    await_result(function(done)
      utils.run = function(cmd, script, env, args, cwd, runner)
        assert.equals("ctest", cmd)
        run_args = args
        run_before(cmd, script, env, args, cwd, runner, done)
      end
      cmake.run_test({})
    end)
    utils.run = run_before
    assert.same({ "--test-dir", config:build_directory_path(), "-L", "smoke" }, run_args)

    vim.ui.select = function(items, _, choose)
      for index, item in ipairs(items) do
        if item == "app (executable)" then
          return choose(item, index)
        end
      end
      error("app missing from picker")
    end
    await_result(function(done)
      cmake.select_build_target(false, done)
    end)
    assert.same({ "app" }, cmake.get_build_target())
    await_result(function(done)
      cmake.select_launch_target(false, done)
    end)
    assert.equals("app", cmake.get_launch_target())
    cmake.launch_args({ fargs = { "two words", "second" } })
    assert.same({ "two words", "second" }, cmake.get_launch_args())
    await_result(function(done)
      cmake.quick_build({ fargs = { "app" } }, done)
    end)
    await_result(function(done)
      cmake.quick_run({ fargs = { "app" } }, done)
    end)

    local dap_config
    package.loaded.dap = {
      run = function(value)
        dap_config = value
      end,
    }
    local debug_results = {}
    cmake.debug({ target = "app", args = { "debug argument" } }, function(result)
      table.insert(debug_results, result)
    end)
    assert.is_true(vim.wait(30000, function()
      return dap_config ~= nil
    end, 20))
    assert.equals(1, #debug_results)
    assert.is_true(debug_results[1]:is_ok())
    assert.equals(artifact.data, dap_config.program)
    assert.same({ "debug argument" }, dap_config.args)

    local clangd = { cmd = { "clangd", "--compile-commands-dir=old" } }
    cmake.clangd_on_new_config(clangd)
    assert.same(
      { "clangd", "--compile-commands-dir=" .. config:build_directory_path() },
      clangd.cmd
    )
    local ccls = { init_options = {} }
    cmake.ccls_on_new_config(ccls)
    assert.equals(config:build_directory_path(), ccls.init_options.compilationDatabaseDirectory)

    local extension
    local picked
    package.loaded.telescope = {
      load_extension = function(name)
        extension = name
      end,
    }
    require("cmake-tools.file_picker").show_target_files = function(target, owner)
      assert.equals(cmake.get_config(), owner)
      picked = target
    end
    cmake.register_telescope_function()
    cmake.show_target_files({ fargs = { "app" } })
    assert.equals("cmake_tools", extension)
    assert.equals("app", picked)

    vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/main.c"))
    local built
    local launched
    cmake.build = function(opt)
      built = opt.target
    end
    cmake.run = function(opt)
      launched = opt
    end
    cmake.build_current_file({ fargs = {} })
    cmake.run_current_file({ fargs = { "source argument" } })
    assert.equals("app", built)
    assert.equals("app", launched.target)
    assert.same({ "source argument" }, launched.args)
    cmake.build = build_before
    cmake.run = launch_before

    await_result(function(done)
      cmake.install({ fargs = { "--prefix", dir .. "/install" } }, done)
    end)
    local binary = vim.fn.has("win32") == 1 and "app.exe" or "app"
    assert.equals(1, vim.fn.filereadable(dir .. "/install/bin/" .. binary))
    await_result(function(done)
      cmake.clean(done)
    end)
    assert.equals(0, vim.fn.filereadable(artifact.data))
  end)
end)
