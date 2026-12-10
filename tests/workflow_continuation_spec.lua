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
end)
