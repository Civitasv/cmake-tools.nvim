-- cmake-tools's API
local utils = require("cmake-tools.utils")
local Types = require("cmake-tools.types")
local const = require("cmake-tools.const")
local Project = require("cmake-tools.project")
local Presets = require("cmake-tools.presets")
local log = require("cmake-tools.log")
local environment = require("cmake-tools.environment")
local Workflow = require("cmake-tools.workflow")
local Editor = require("cmake-tools.editor")
local Pickers = require("cmake-tools.pickers")
local SettingsUI = require("cmake-tools.settings_ui")

-- Keep the ProjectContext as the single source of truth for the active Config.
local project_context

local cmake = {}

local function current_context()
  return project_context
end

local function current_config()
  return project_context and project_context.config
end

---@class cmake.CommandOpts : vim.api.keyset.create_user_command.command_args
---@field target? string
---@field args? string[]

--- Setup cmake-tools
---@param values table
function cmake.setup(values)
  const.setup(values)
  Project.setup(const)

  require("cmake-tools.notification").setup(const.cmake_notifications)

  if project_context then
    project_context:invalidate()
  end
  project_context = Project.new(const)
  local config = current_config()

  local is_executor_installed = utils.get_executor(config.executor.name).is_installed()
  local is_runner_installed = utils.get_runner(config.runner.name).is_installed()
  if type(is_executor_installed) == "string" then
    log.error(is_executor_installed)
  end
  if type(is_runner_installed) == "string" then
    log.error(is_runner_installed)
  end

  cmake.register_telescope_function()
  cmake.register_dap_function()
  cmake.register_autocmd()
  cmake.register_autocmd_provided_by_users()
  cmake.register_scratch_buffer(config.executor.name, config.runner.name)
end

--- Generate build system for this project, much like the `cmake command`
---@param opt cmake.CommandOpts
---@param callback? fun(result: cmake.Result)
function cmake.generate(opt, callback)
  return Workflow.generate(project_context, cmake, current_context, opt, callback)
end

--- Clean targets
---@param callback? fun(result: cmake.Result)
function cmake.clean(callback)
  return Workflow.clean(project_context, callback)
end

---@class cmake.BuildOpts:cmake.CommandOpts
---@field wrap_call string[]?

--- Build this project using the make toolchain of target platform
--- think it as `cmake --build .`
---@param opt? cmake.BuildOpts
---@param callback? fun(result: cmake.Result)
function cmake.build(opt, callback)
  return Workflow.build(project_context, cmake, current_context, opt, callback)
end

---@param opt vim.api.keyset.create_user_command.command_args
---@param callback? fun(result: cmake.Result)
function cmake.quick_build(opt, callback)
  return Workflow.quick_build(project_context, cmake, current_context, opt, callback)
end

function cmake.stop_executor()
  utils.stop_executor(current_config().executor)
end

function cmake.stop_runner()
  utils.stop_runner(current_config().runner)
end

---@class cmake.InstallOpts: cmake.CommandOpts
---@field wrap_call string[]?

--- CMake install targets
---@param opt? cmake.InstallOpts
---@param callback? fun(result: cmake.Result)
function cmake.install(opt, callback)
  return Workflow.install(project_context, opt, callback)
end

function cmake.close_executor()
  utils.close_executor(current_config().executor)
end

function cmake.close_runner()
  utils.close_runner(current_config().runner)
end

function cmake.open_executor()
  utils.show_executor(current_config().executor)
end

function cmake.open_runner()
  utils.show_runner(current_config().runner)
end

function cmake.open_cache()
  local path = cmake.get_build_directory() .. "/CMakeCache.txt"
  local file = io.open(path, "r")
  if file then
    file:close()
    vim.cmd("edit " .. path)
  else
    vim.notify("CMakeCache.txt not found", vim.log.levels.ERROR)
  end
end

---@param path string
---@param vars table<string, string|number|table>
---@return string
function cmake.substitute_path(path, vars)
  return SettingsUI.substitute_path(path, vars)
end

---@param target string
---@return string
function cmake.get_launch_path(target)
  return SettingsUI.get_launch_path(project_context, cmake, target)
end

---@class cmake.RunOpts:cmake.CommandOpts
---@field wrap_call string[]?

-- Run executable targets
---@param opt? cmake.RunOpts
---@param callback? fun(result: cmake.Result)
function cmake.run(opt, callback)
  return Workflow.run(project_context, cmake, current_context, opt, callback)
end

---@param opt vim.api.keyset.create_user_command.command_args
---@param callback? fun(result: cmake.Result)
function cmake.quick_run(opt, callback)
  return Workflow.quick_run(project_context, cmake, current_context, opt, callback)
end

-- Set args for launch target
---@param opt vim.api.keyset.create_user_command.command_args
function cmake.launch_args(opt)
  local config = current_config()
  if utils.has_active_job(config.runner, config.executor) then
    return
  end

  if cmake.get_launch_target() ~= nil then
    if not config.target_settings[cmake.get_launch_target()] then
      config.target_settings[cmake.get_launch_target()] = {}
    end

    config.target_settings[cmake.get_launch_target()].args = utils.deepcopy(opt.fargs)
  end
end

---@param callback? fun(result: cmake.Result)
function cmake.select_build_type(callback)
  return Pickers.select_build_type(project_context, cmake, current_context, callback)
end

---@param callback? fun(result: cmake.Result)
function cmake.select_kit(callback)
  return Pickers.select_kit(project_context, cmake, current_context, callback)
end

---@param callback? fun(result: cmake.Result)
function cmake.select_configure_preset(callback)
  return Pickers.select_configure_preset(project_context, cmake, current_context, callback)
end

---@param callback? fun(result: cmake.Result)
function cmake.select_test_preset(callback)
  return Pickers.select_test_preset(project_context, cmake, current_context, callback)
end

---@param callback? fun(result: cmake.Result)
function cmake.select_build_preset(callback)
  return Pickers.select_build_preset(project_context, cmake, current_context, callback)
end

---@param regenerate boolean
---@param callback? fun(result: cmake.Result)
function cmake.select_build_target(regenerate, callback)
  return Pickers.select_build_target(project_context, cmake, current_context, regenerate, callback)
end

---@param callback? fun(result: cmake.Result)
function cmake.get_cmake_launch_targets(callback)
  return Pickers.get_cmake_launch_targets(project_context, cmake, current_context, callback)
end

---@param regenerate boolean
---@param callback? fun(result: cmake.Result)
function cmake.select_launch_target(regenerate, callback)
  return Pickers.select_launch_target(project_context, cmake, current_context, regenerate, callback)
end

---@return cmake.BaseVars
function cmake.get_base_vars()
  return SettingsUI.get_base_vars(project_context)
end

---@param target string
---@return cmake.BaseVars?
function cmake.get_target_vars(target)
  return SettingsUI.get_target_vars(project_context, target)
end

function cmake.settings()
  return SettingsUI.settings(project_context, cmake)
end

---@param opt vim.api.keyset.create_user_command.command_args
function cmake.target_settings(opt)
  return SettingsUI.target_settings(project_context, cmake, opt)
end

---@param opt vim.api.keyset.create_user_command.command_args
---@param callback? fun(result: cmake.Result)
function cmake.run_test(opt, callback)
  return Workflow.run_test(project_context, cmake, current_context, opt, callback)
end

---@param opt cmake.RunOpts
function cmake.run_current_file(opt)
  return Pickers.run_current_file(project_context, cmake, current_context, opt)
end

---@param opt vim.api.keyset.create_user_command.command_args
function cmake.build_current_file(opt)
  return Pickers.build_current_file(project_context, cmake, current_context, opt)
end

--[[ Getters ]]
---@return Config
function cmake.get_config()
  return current_config()
end

---@return string[]?
function cmake.get_build_target()
  return current_config().build_target
end

---@return string?
function cmake.get_build_target_path()
  local result = current_config():get_build_target()
  local target_path = result.data
  return target_path
end

---@return string?
function cmake.get_launch_target()
  return current_config().launch_target
end

---@return string?
function cmake.get_launch_target_path()
  local result = current_config():get_launch_target()
  local target_path = result.data
  return target_path
end

---Preserve the public v1 error Result while internal callers always receive a map.
---@return table<string,cmake.Target>|cmake.Result
function cmake.get_model_info()
  local targets, err = current_config():get_code_model_info()
  return err or targets
end

---@return string[]
function cmake.get_launch_args()
  local config = current_config()
  if cmake.get_launch_target() == nil then
    return {}
  end
  if
    config.target_settings[cmake.get_launch_target()]
    and config.target_settings[cmake.get_launch_target()].args
  then
    return config.target_settings[cmake.get_launch_target()].args
  end

  return {}
end

---@return table<string, string>
function cmake.get_build_environment()
  return environment.get_build_environment_table(current_config())
end

---@param target? string
---@return table<string, string>
function cmake.get_run_environment(target)
  return environment.get_run_environment_table(
    current_config(),
    target and target or cmake.get_launch_target()
  )
end

---@return string?
function cmake.get_build_type()
  return current_config().build_type
end

---@return string?
function cmake.get_kit()
  return current_config().kit
end

---@return string?
function cmake.get_configure_preset()
  return current_config().configure_preset
end

---@return string?
function cmake.get_build_preset()
  return current_config().build_preset
end

---@return string?
function cmake.get_test_preset()
  return current_config().test_preset
end

---@return Path?
function cmake.get_build_directory()
  return current_config().build_directory
end

---@return boolean
function cmake.is_cmake_project()
  local result = utils.get_cmake_configuration(current_config().cwd)
  return result.code == Types.SUCCESS
end

---@return boolean
function cmake.has_cmake_preset()
  return Presets.exists(current_config().cwd)
end

---@return cmake.Result
function cmake.get_build_targets()
  return current_config():build_targets()
end

---@return cmake.Result
function cmake.get_launch_targets()
  return current_config():launch_targets()
end

---@return string[]
function cmake.get_generate_options()
  return current_config():generate_options()
end

---@return string[]
function cmake.get_build_options()
  return current_config():build_options()
end

--[[ end ]]

function cmake.configure_compile_commands()
  return Editor.configure_compile_commands(project_context, cmake)
end

function cmake.copy_compile_commands()
  return Editor.copy_compile_commands(project_context)
end

function cmake.compile_commands_from_soft_link()
  return Editor.compile_commands_from_soft_link(project_context)
end

function cmake.compile_commands_from_lsp()
  return Editor.compile_commands_from_lsp(project_context, cmake)
end

---@param new_config table
function cmake.clangd_on_new_config(new_config)
  return Editor.clangd_on_new_config(project_context, new_config)
end

---@param new_config table
function cmake.ccls_on_new_config(new_config)
  return Editor.ccls_on_new_config(project_context, new_config)
end

---@param cwd_path vim.api.keyset.create_user_command.command_args
function cmake.select_cwd(cwd_path)
  return Pickers.select_cwd(project_context, cmake, current_context, cwd_path)
end

---@param cwd_path vim.api.keyset.create_user_command.command_args|{ args: string }
function cmake.select_build_dir(cwd_path)
  return Pickers.select_build_dir(project_context, cmake, current_context, cwd_path)
end

function cmake.create_regenerate_on_save_autocmd()
  return Editor.create_regenerate_on_save_autocmd(project_context, cmake, current_context)
end

function cmake.register_autocmd()
  return Editor.register_autocmd(current_context, cmake)
end

function cmake.register_autocmd_provided_by_users()
  return Editor.register_autocmd_provided_by_users(cmake)
end

---@param executor string
---@param runner string
function cmake.register_scratch_buffer(executor, runner)
  return Editor.register_scratch_buffer(project_context, cmake, executor, runner, current_context)
end

function cmake.register_dap_function()
  -- Debug executable targets
  ---@param opt cmake.CommandOpts
  ---@param callback? fun(result: cmake.Result)
  function cmake.debug(opt, callback)
    return Workflow.debug(project_context, cmake, current_context, opt, callback)
  end

  ---@param opt vim.api.keyset.create_user_command.command_args
  ---@param callback? fun(result: cmake.Result)
  function cmake.quick_debug(opt, callback)
    return Workflow.quick_debug(project_context, cmake, current_context, opt, callback)
  end

  ---@param opt vim.api.keyset.create_user_command.command_args
  function cmake.debug_current_file(opt)
    return Pickers.debug_current_file(project_context, cmake, current_context, opt)
  end

  --- CMake debug
  vim.api.nvim_create_user_command(
    "CMakeDebug", -- name
    cmake.debug, -- command
    { -- opts
      nargs = "*",
      desc = "CMake debug",
    }
  )

  --- CMake quick debug
  vim.api.nvim_create_user_command(
    "CMakeQuickDebug", -- name
    cmake.quick_debug, -- command
    { -- opts
      nargs = "*",
      desc = "CMake quick debug",
    }
  )

  --- CMake debug current file
  vim.api.nvim_create_user_command(
    "CMakeDebugCurrentFile", -- name
    cmake.debug_current_file, -- command
    { -- opts
      nargs = "*",
      desc = "CMake debug current file",
    }
  )
end

function cmake.register_telescope_function()
  local has_telescope, telescope = pcall(require, "telescope")
  if has_telescope then
    telescope.load_extension("cmake_tools")

    ---@param opt vim.api.keyset.create_user_command.command_args
    function cmake.show_target_files(opt)
      return Pickers.show_target_files(project_context, cmake, current_context, opt)
    end

    --- CMake show files
    vim.api.nvim_create_user_command(
      "CMakeShowTargetFiles", -- name
      cmake.show_target_files, -- command
      { -- opts
        nargs = "*",
        desc = "CMake show cmake model files or target",
      }
    )
  end
end

return cmake
