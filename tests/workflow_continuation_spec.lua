describe("asynchronous workflow continuation", function()
  local root
  local dir
  local cmake
  local utils
  local execute
  local pending
  local launches
  local original_dap
  local original_select
  local original_list
  local original_ctest_run
  local original_build

  before_each(function()
    root = vim.fn.getcwd()
    dir = vim.fn.tempname()
    for _, name in ipairs({ "a", "b" }) do
      vim.fn.mkdir(dir .. "/" .. name .. "/build", "p")
      vim.fn.writefile(
        { "cmake_minimum_required(VERSION 3.15)", "project(fixture NONE)" },
        dir .. "/" .. name .. "/CMakeLists.txt"
      )
      vim.fn.writefile({ name }, dir .. "/" .. name .. "/build/compile_commands.json")
    end
    vim.cmd("cd " .. vim.fn.fnameescape(dir .. "/a"))
    cmake = require("cmake-tools")
    utils = require("cmake-tools.utils")
    cmake.setup({
      cmake_use_preset = false,
      cmake_build_directory = "build",
      cmake_regenerate_on_save = false,
      cmake_virtual_text_support = false,
      cmake_compile_commands_options = {
        action = "copy",
        target = function()
          return dir .. "/b"
        end,
      },
    })
    original_dap = package.loaded.dap
    original_select = vim.ui.select
    local ctest = require("cmake-tools.test.ctest")
    original_list = ctest.list_all_tests
    original_ctest_run = ctest.run
    original_build = cmake.build
    execute = utils.execute
    launches = 0
    pending = nil
    utils.execute = function(_, _, _, _, _, _, callback)
      launches = launches + 1
      pending = callback
    end
  end)

  after_each(function()
    utils.execute = execute
    package.loaded.dap = original_dap
    vim.ui.select = original_select
    local ctest = require("cmake-tools.test.ctest")
    ctest.list_all_tests = original_list
    ctest.run = original_ctest_run
    cmake.build = original_build
    vim.cmd("cd " .. vim.fn.fnameescape(root))
    vim.fn.delete(dir, "rf")
  end)

  local function success()
    return require("cmake-tools.result"):new(require("cmake-tools.types").SUCCESS)
  end

  it("does not publish a configure reply after the source root changes in place", function()
    local completed
    cmake.generate({ fargs = {} }, function(result)
      completed = result
    end)
    assert.is_function(pending)
    cmake.get_config().cwd = dir .. "/b"
    pending(success())
    assert.is_not_nil(completed)
    assert.equals(0, vim.fn.filereadable(dir .. "/b/compile_commands.json"))
  end)

  it("finishes an obsolete auto-configure build without starting another project task", function()
    local results = {}
    cmake.build({ target = "app" }, function(result)
      table.insert(results, result)
    end)
    assert.is_function(pending)
    vim.cmd("cd " .. vim.fn.fnameescape(dir .. "/b"))
    pending(success())
    assert.equals(1, launches)
    assert.equals(1, #results)
    assert.is_false(results[1]:is_ok())
  end)

  it("stops an obsolete CTest auto-configure and reports completion", function()
    local results = {}
    cmake.run_test({ fargs = {} }, function(result)
      table.insert(results, result)
    end)
    assert.is_function(pending)
    vim.cmd("cd " .. vim.fn.fnameescape(dir .. "/b"))
    pending(success())
    assert.equals(1, launches)
    assert.equals(1, #results)
    assert.is_false(results[1]:is_ok())
  end)

  it("does not launch an old CTest selection in a new project", function()
    local ctest = require("cmake-tools.test.ctest")
    local selection
    local runs = 0
    local results = {}
    cmake.get_config().get_codemodel_targets = function()
      return success()
    end
    ctest.list_all_tests = function(_, _, callback)
      callback({ { name = "fixture", labels = {} } })
    end
    ctest.run = function()
      runs = runs + 1
    end
    vim.ui.select = function(_, _, callback)
      selection = callback
    end
    cmake.run_test({ fargs = {} }, function(result)
      table.insert(results, result)
    end)
    assert.is_function(selection)
    vim.cmd("cd " .. vim.fn.fnameescape(dir .. "/b"))
    selection("fixture", 2)
    assert.equals(0, runs)
    assert.is_nil(cmake.get_config().selected_test)
    assert.equals(1, #results)
    assert.is_false(results[1]:is_ok())
  end)

  it("does not retry a debug workflow when configure fails", function()
    local results = {}
    package.loaded.dap = {
      run = function()
        error("must not launch")
      end,
    }
    vim.fn.delete(cmake.get_config():build_directory_path(), "rf")
    cmake.get_config().build_type = "Debug"
    cmake.debug({ fargs = {} }, function(result)
      table.insert(results, result)
    end)
    assert.is_function(pending)
    pending(
      require("cmake-tools.result"):new_error(
        require("cmake-tools.types").CMAKE_RUN_FAILED,
        "configure failed"
      )
    )
    assert.equals(1, launches)
    assert.equals(1, #results)
    assert.is_false(results[1]:is_ok())
  end)

  it("does not launch a quick build selected in a previous project", function()
    local selection
    local builds = 0
    local results = {}
    cmake.get_config().build_targets = function()
      return require("cmake-tools.result"):new(require("cmake-tools.types").SUCCESS, {
        targets = { "app" },
        display_targets = { "app" },
      })
    end
    vim.ui.select = function(_, _, callback)
      selection = callback
    end
    cmake.build = function()
      builds = builds + 1
    end
    cmake.quick_build({ fargs = {} }, function(result)
      table.insert(results, result)
    end)
    assert.is_function(selection)
    vim.cmd("cd " .. vim.fn.fnameescape(dir .. "/b"))
    selection("app", 1)
    assert.is_true(vim.wait(5000, function()
      return builds > 0 or #results > 0
    end, 20))
    assert.equals(0, builds)
    assert.equals(1, #results)
    assert.is_false(results[1]:is_ok())
  end)

  it("handles unconfigured current-file commands without throwing", function()
    vim.fn.delete(cmake.get_config():build_directory_path(), "rf")
    vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/a/main.c"))
    cmake.run_current_file({ fargs = {} })
    cmake.build_current_file({ fargs = {} })
    cmake.debug_current_file({ fargs = {} })
  end)

  it("ignores stale current-file picker selections after project switch", function()
    local selection
    local runs = 0
    local builds = 0
    local debugs = 0
    local orig_run = cmake.run
    local orig_debug = cmake.debug
    cmake.run = function()
      runs = runs + 1
    end
    cmake.build = function()
      builds = builds + 1
    end
    cmake.debug = function()
      debugs = debugs + 1
    end
    local config = cmake.get_config()
    local source = vim.fs.normalize(dir .. "/a/main.c")
    local sources_result = require("cmake-tools.result"):new(require("cmake-tools.types").SUCCESS, {
      sources = {
        { path = source, type = "executable", name = "app1", display_name = "app1 (executable)" },
        { path = source, type = "executable", name = "app2", display_name = "app2 (executable)" },
      },
    })
    config.launch_targets_with_sources = function()
      return sources_result
    end
    config.build_targets_with_sources = function()
      return sources_result
    end
    vim.cmd("edit " .. vim.fn.fnameescape(source))
    vim.ui.select = function(_, _, callback)
      selection = callback
    end

    local ok, err = pcall(function()
      cmake.run_current_file({ fargs = {} })
      assert.is_function(selection)
      local run_pick = selection
      selection = nil
      cmake.build_current_file({ fargs = {} })
      local build_pick = selection
      selection = nil
      cmake.debug_current_file({ fargs = {} })
      local debug_pick = selection

      vim.cmd("cd " .. vim.fn.fnameescape(dir .. "/b"))
      run_pick("app1 (executable)", 1)
      build_pick("app1 (executable)", 1)
      debug_pick("app1 (executable)", 1)

      local drained = false
      vim.schedule(function()
        drained = true
      end)
      assert.is_true(vim.wait(5000, function()
        return drained
      end, 20))
      assert.equals(0, runs)
      assert.equals(0, builds)
      assert.equals(0, debugs)
    end)

    cmake.run = orig_run
    cmake.debug = orig_debug
    assert.is_true(ok, err)
  end)

  it("auto-configures show_target_files without error and guards stale selection", function()
    local saved_telescope = package.loaded.telescope
    local file_picker = require("cmake-tools.file_picker")
    local orig_show = file_picker.show_target_files
    local shown = {}
    local selection
    package.loaded.telescope = { load_extension = function() end }
    cmake.register_telescope_function()
    file_picker.show_target_files = function(target)
      table.insert(shown, target)
    end
    vim.ui.select = function(_, _, callback)
      selection = callback
    end

    local ok, err = pcall(function()
      local config = cmake.get_config()
      vim.fn.delete(config:build_directory_path(), "rf")
      cmake.show_target_files({ fargs = {} })
      assert.is_function(pending)

      -- Simulate configure creating build dir and codemodel targets
      vim.fn.mkdir(config:build_directory_path(), "p")
      config.build_targets = function()
        return require("cmake-tools.result"):new(require("cmake-tools.types").SUCCESS, {
          targets = { "all", "app" },
          display_targets = { "all", "app (executable)" },
        })
      end
      pending(success())
      assert.is_function(selection)

      -- Switching projects invalidates the delayed picker selection
      vim.cmd("cd " .. vim.fn.fnameescape(dir .. "/b"))
      selection("app (executable)", 1)
      local drained = false
      vim.schedule(function()
        drained = true
      end)
      assert.is_true(vim.wait(5000, function()
        return drained
      end, 20))
      assert.same({}, shown)
    end)

    file_picker.show_target_files = orig_show
    package.loaded.telescope = saved_telescope
    assert.is_true(ok, err)
  end)

  it("invokes callbacks on missing dap, quick_debug target errors, and active jobs", function()
    package.loaded.dap = nil
    local missing_dap_res
    cmake.debug({ fargs = {} }, function(result)
      missing_dap_res = result
    end)
    assert.is_not_nil(missing_dap_res)
    assert.is_false(missing_dap_res:is_ok())

    local quick_debug_res
    cmake.quick_debug({ fargs = {} }, function(result)
      quick_debug_res = result
    end)
    assert.is_not_nil(quick_debug_res)
    assert.is_false(quick_debug_res:is_ok())

    local has_active = utils.has_active_job
    utils.has_active_job = function()
      return true
    end
    local ok, err = pcall(function()
      local test_res
      cmake.run_test({ fargs = {} }, function(result)
        test_res = result
      end)
      assert.equals(require("cmake-tools.types").ANOTHER_JOB_RUNNING, test_res.code)

      package.loaded.dap = { run = function() end }
      local debug_res
      cmake.debug({ fargs = {} }, function(result)
        debug_res = result
      end)
      assert.equals(require("cmake-tools.types").ANOTHER_JOB_RUNNING, debug_res.code)
    end)
    utils.has_active_job = has_active
    assert.is_true(ok, err)
  end)

  it("executes :CMakeClean user command without passing command table as callback", function()
    vim.cmd("runtime plugin/cmake-tools.lua")
    vim.cmd("CMakeClean")
    assert.equals(0, launches)
  end)

  for _, action in ipairs({ "run", "debug" }) do
    it("stops " .. action .. " after one successful configure without a model", function()
      local config = cmake.get_config()
      config.launch_target = "app"
      config.build_type = "Debug"
      package.loaded.dap = {
        run = function()
          error("unexpected launch")
        end,
      }
      local results = {}
      cmake[action]({}, function(r)
        table.insert(results, r)
      end)
      pending(success())
      assert.equals(1, launches)
      assert.equals(1, #results)
      assert.equals(require("cmake-tools.types").NOT_CONFIGURED, results[1].code)
    end)
  end

  it("completes CTest once for empty discovery and once for cancellation", function()
    local ctest = require("cmake-tools.test.ctest")
    cmake.get_config().get_codemodel_targets = success
    vim.ui.select = function(_, _, cb)
      cb(nil, nil)
    end
    local results = {}
    for _, tests in ipairs({ {}, { { name = "fixture", labels = {} } } }) do
      ctest.list_all_tests = function(_, _, cb)
        cb(tests)
      end
      cmake.run_test({}, function(r)
        table.insert(results, r)
      end)
    end
    assert.equals(2, #results)
    assert.is_false(results[1]:is_ok())
    assert.is_false(results[2]:is_ok())
  end)

  it("reports an empty launch list without opening an empty picker", function()
    local cfg = cmake.get_config()
    cfg.launch_target = "gone"
    cfg.get_codemodel_targets = function()
      return require("cmake-tools.result"):new(0, {})
    end
    vim.ui.select = function()
      error("empty picker")
    end
    local results = {}
    cmake.run({}, function(result)
      table.insert(results, result)
    end)
    assert.equals(1, #results)
    assert.equals(require("cmake-tools.types").NOT_SELECT_LAUNCH_TARGET, results[1].code)
  end)
end)
