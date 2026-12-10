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
    }) do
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
end)
