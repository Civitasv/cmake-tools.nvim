--- The cmake-tools plugin for neovim v0.10.0+.
-- This plugin is intended to support cmake integration in neovim.

local function call_cmake(fn, fixed_arg)
  return function(opts)
    local cmake_tools = require("cmake-tools")
    if fixed_arg ~= nil then
      return cmake_tools[fn](fixed_arg)
    end
    return cmake_tools[fn](opts)
  end
end

local function call_cmake_noargs(fn)
  return function()
    return require("cmake-tools")[fn]()
  end
end

---------------- Commands ------------------

--- CMake
vim.api.nvim_create_user_command(
  "CMakeGenerate", -- name
  call_cmake("generate"), -- command
  { -- opts
    nargs = "*",
    bang = true,
    desc = "CMake configure",
  }
)

--- CMake clean
vim.api.nvim_create_user_command(
  "CMakeClean", -- name
  call_cmake_noargs("clean"), -- command
  { -- opts
    nargs = 0,
    desc = "Clean CMake result",
  }
)

--- CMake build
vim.api.nvim_create_user_command(
  "CMakeBuild", -- name
  call_cmake("build"), -- command
  { -- opts
    nargs = "*",
    bang = true,
    desc = "CMake build",
  }
)

--- CMake quick build
vim.api.nvim_create_user_command(
  "CMakeQuickBuild", -- name
  call_cmake("quick_build"), -- command
  { -- opts
    nargs = "?",
    desc = "CMake quick build",
  }
)

--- CMake install
vim.api.nvim_create_user_command(
  "CMakeInstall", -- name
  call_cmake("install"), -- command
  { -- opts
    nargs = "*",
    desc = "CMake install",
  }
)
--- CMake stop
vim.api.nvim_create_user_command(
  "CMakeStopExecutor", -- name
  call_cmake_noargs("stop_executor"), -- command
  { -- opts
    desc = "CMake stop executor",
  }
)
vim.api.nvim_create_user_command(
  "CMakeStopRunner", -- name
  call_cmake_noargs("stop_runner"), -- command
  { -- opts
    desc = "CMake stop runner",
  }
)

--- CMake close executor
vim.api.nvim_create_user_command(
  "CMakeCloseExecutor", -- name
  call_cmake_noargs("close_executor"), -- command
  { -- opts
    desc = "Close CMake executor window",
  }
)

--- CMake close runner
vim.api.nvim_create_user_command(
  "CMakeCloseRunner", -- name
  call_cmake_noargs("close_runner"), -- command
  { -- opts
    desc = "Close CMake runner window",
  }
)

--- CMake open executor
vim.api.nvim_create_user_command(
  "CMakeOpenExecutor", -- name
  call_cmake_noargs("open_executor"), -- command
  { -- opts
    desc = "Open CMake executor window",
  }
)

--- CMake open runner
vim.api.nvim_create_user_command(
  "CMakeOpenRunner", -- name
  call_cmake_noargs("open_runner"), -- command
  { -- opts
    desc = "Open CMake runner window",
  }
)

--- CMake open cache
vim.api.nvim_create_user_command(
  "CMakeOpenCache", -- name
  call_cmake_noargs("open_cache"), -- command
  { -- opts
    desc = "Open CMakeCache.txt",
  }
)

--- CMake run
vim.api.nvim_create_user_command(
  "CMakeRun", -- name
  call_cmake("run"), -- command
  { -- opts
    nargs = "*",
    desc = "CMake run",
  }
)

--- CMake quick run
vim.api.nvim_create_user_command(
  "CMakeQuickRun", -- name
  call_cmake("quick_run"), -- command
  { -- opts
    nargs = "*",
    desc = "CMake quick run",
  }
)

--- CMake run current file
vim.api.nvim_create_user_command(
  "CMakeRunCurrentFile", -- name
  call_cmake("run_current_file"), -- command
  { -- opts
    nargs = "*",
    desc = "CMake run current file",
  }
)

--- CMake build current file
vim.api.nvim_create_user_command(
  "CMakeBuildCurrentFile", -- name
  call_cmake("build_current_file"), -- command
  { -- opts
    nargs = "*",
    desc = "CMake build current file",
  }
)

--- CMake launch args
vim.api.nvim_create_user_command(
  "CMakeLaunchArgs", -- name
  call_cmake("launch_args"), -- command
  { -- opts
    nargs = "*",
    desc = "CMake launch args",
  }
)

--- CMake select build type
vim.api.nvim_create_user_command(
  "CMakeSelectBuildType", -- name
  call_cmake_noargs("select_build_type"), -- command
  { -- opts
    nargs = 0,
    desc = "CMake select build type",
  }
)

--- CMake select kit
vim.api.nvim_create_user_command(
  "CMakeSelectKit", -- name
  call_cmake_noargs("select_kit"), -- command
  { -- opts
    nargs = 0,
    desc = "CMake select cmake kit",
  }
)

--- CMake scan for kits
vim.api.nvim_create_user_command(
  "CMakeScanForKits", -- name
  call_cmake_noargs("scan_for_kits"), -- command
  { -- opts
    nargs = 0,
    desc = "CMake scan for kits",
  }
)

--- CMake select configure preset
vim.api.nvim_create_user_command(
  "CMakeSelectConfigurePreset", -- name
  call_cmake_noargs("select_configure_preset"), -- command
  { -- opts
    nargs = 0,
    desc = "CMake select configure preset",
  }
)

--- CMake select build preset
vim.api.nvim_create_user_command(
  "CMakeSelectBuildPreset", -- name
  call_cmake_noargs("select_build_preset"), -- command
  { -- opts
    nargs = 0,
    desc = "CMake select build preset",
  }
)

--- CMake select test preset
vim.api.nvim_create_user_command(
  "CMakeSelectTestPreset", -- name
  call_cmake_noargs("select_test_preset"), -- command
  { -- opts
    nargs = 0,
    desc = "CMake select test preset",
  }
)

--- CMake select build target
vim.api.nvim_create_user_command(
  "CMakeSelectBuildTarget", -- name
  call_cmake("select_build_target", true), -- command
  { -- opts
    nargs = 0,
    desc = "CMake select build target",
  }
)

--- CMake select launch target
vim.api.nvim_create_user_command(
  "CMakeSelectLaunchTarget", -- name
  call_cmake("select_launch_target", true), -- command
  { -- opts
    nargs = 0,
    desc = "CMake select launch target",
  }
)

--- CMake configure environment variables for launch target
vim.api.nvim_create_user_command(
  "CMakeTargetSettings", -- name
  call_cmake("target_settings"), -- command
  { -- opts
    nargs = "*",
    desc = "configure target settings",
  }
)

--- CMake configure build environment variables
vim.api.nvim_create_user_command(
  "CMakeSettings", -- name
  call_cmake_noargs("settings"), -- command
  { -- opts
    nargs = 0,
    desc = "configure base settings",
  }
)

--- CMake select cwd (source dir)
vim.api.nvim_create_user_command(
  "CMakeSelectCwd", -- name
  call_cmake("select_cwd"), -- command
  { -- opts
    nargs = "?",
    desc = "CMake select cwd",
  }
)

--- CMake select build dir
vim.api.nvim_create_user_command(
  "CMakeSelectBuildDir", -- name
  call_cmake("select_build_dir"), -- command
  { -- opts
    nargs = "?",
    desc = "CMake select build dir",
  }
)

--- CMake run tests
vim.api.nvim_create_user_command(
  "CMakeRunTest", -- name
  call_cmake("run_test"), -- command
  { -- opts
    nargs = "*",
    desc = "CMake run test",
  }
)
--- CMake quick start
vim.api.nvim_create_user_command(
  "CMakeQuickStart", -- name
  function(opts)
    require("cmake-tools.quickstart").quick_start(opts)
  end, -- command
  { -- opts
    nargs = 0,
    desc = "CMake run quickstart",
  }
)
