describe("public CMake integration surface", function()
  it("exports the documented workflow and query entry points", function()
    local cmake = require("cmake-tools")
    local functions = {
      "setup",
      "generate",
      "build",
      "quick_build",
      "clean",
      "install",
      "run",
      "quick_run",
      "run_test",
      "run_current_file",
      "build_current_file",
      "select_build_type",
      "select_kit",
      "scan_for_kits",
      "select_configure_preset",
      "select_build_preset",
      "select_test_preset",
      "select_build_target",
      "select_launch_target",
      "get_build_directory",
      "get_build_targets",
      "get_launch_targets",
      "get_launch_target_path",
      "get_model_info",
      "get_config",
      "get_build_target",
      "get_build_target_path",
      "get_launch_target",
      "get_launch_args",
      "get_build_environment",
      "get_run_environment",
      "get_build_type",
      "get_kit",
      "get_configure_preset",
      "get_build_preset",
      "get_test_preset",
      "get_generate_options",
      "get_build_options",
      "is_cmake_project",
      "has_cmake_preset",
      "launch_args",
      "open_cache",
      "open_executor",
      "open_runner",
      "close_executor",
      "close_runner",
      "stop_executor",
      "stop_runner",
      "settings",
      "target_settings",
      "select_cwd",
      "select_build_dir",
      "clangd_on_new_config",
      "ccls_on_new_config",
    }
    for _, name in ipairs(functions) do
      assert.equals("function", type(cmake[name]), name)
    end
    cmake.register_dap_function()
    assert.equals("function", type(cmake.debug))
  end)

  it("registers user commands", function()
    vim.cmd("runtime plugin/cmake-tools.lua")
    local commands = vim.api.nvim_get_commands({})
    for _, name in ipairs({
      "CMakeGenerate",
      "CMakeBuild",
      "CMakeClean",
      "CMakeInstall",
      "CMakeRun",
      "CMakeRunTest",
      "CMakeQuickStart",
      "CMakeSelectBuildPreset",
      "CMakeSelectLaunchTarget",
      "CMakeSettings",
      "CMakeTargetSettings",
      "CMakeQuickBuild",
      "CMakeQuickRun",
      "CMakeBuildCurrentFile",
      "CMakeRunCurrentFile",
      "CMakeLaunchArgs",
      "CMakeSelectBuildType",
      "CMakeSelectKit",
      "CMakeScanForKits",
      "CMakeSelectConfigurePreset",
      "CMakeSelectTestPreset",
      "CMakeSelectBuildTarget",
      "CMakeSelectCwd",
      "CMakeSelectBuildDir",
      "CMakeOpenExecutor",
      "CMakeOpenRunner",
      "CMakeOpenCache",
      "CMakeCloseExecutor",
      "CMakeCloseRunner",
      "CMakeStopExecutor",
      "CMakeStopRunner",
    }) do
      assert.is_not_nil(commands[name], name)
    end
    assert.is_true(commands.CMakeGenerate.bang)
    assert.is_true(commands.CMakeBuild.bang)
    assert.equals("*", commands.CMakeGenerate.nargs)
    assert.equals("*", commands.CMakeBuild.nargs)
    assert.equals("?", commands.CMakeQuickBuild.nargs)
    assert.equals("?", commands.CMakeSelectCwd.nargs)
    assert.equals("*", commands.CMakeRunTest.nargs)
    for _, name in ipairs({ "CMakeDebug", "CMakeQuickDebug", "CMakeDebugCurrentFile" }) do
      assert.is_not_nil(commands[name], name)
    end
  end)

  it("exposes the execution adapter protocol for both roles", function()
    for _, role in ipairs({ "executors", "runners" }) do
      local registry = require("cmake-tools." .. role)
      for _, name in ipairs({ "terminal", "quickfix", "toggleterm", "overseer", "vimux" }) do
        for _, method in ipairs({ "run", "stop", "show", "close", "has_active_job", "is_installed" }) do
          assert.equals(
            "function",
            type(registry[name][method]),
            role .. "." .. name .. "." .. method
          )
        end
      end
    end
  end)

  it("loads zero plenary modules during plugin initialization", function()
    local cmake = require("cmake-tools")
    cmake.setup({ cmake_regenerate_on_save = false, cmake_virtual_text_support = false })
    for name in pairs(package.loaded) do
      assert.is_nil(name:match("^plenary"), "Unexpected plenary dependency loaded: " .. name)
    end
  end)
end)
