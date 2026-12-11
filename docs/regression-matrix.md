# Regression matrix

All core suites run in isolated temporary `HOME`/`XDG_*` directories via the
zero-dependency built-in runner (`tests/runner.lua`) with a 90s suite timeout.

## Feature and contract coverage

| Feature / contract | Executable evidence | Remaining / platform notes |
| --- | --- | --- |
| Setup, commands, public API, zero plenary | `public_api_spec`, `lifecycle_contract_spec`, `workflow_regression_spec` | Lazy command registration verified; `setup()` resets omitted defaults |
| Configure, build, automatic configure | `cmake_workflow_spec`, `preset_workflow_spec`, `workflow_regression_spec`, `process_lifecycle_spec` | Active executor rejection, stop, and real configure cancellation verified |
| Quick Build / Run, target selection | `cmake_workflow_spec`, `workflow_regression_spec`, `workflow_continuation_spec` | Picker selection, cancellation, and project-switch guards verified |
| Run, launch args, working directory, wrapper | `cmake_workflow_spec`, `workflow_regression_spec`, `run_unconfigured_spec` | Target args/env overrides and wrapper boundaries verified |
| Clean, Install, bang commands, cache editor | `cmake_workflow_spec`, `workflow_regression_spec`, `clean_unconfigured_spec`, `windows_workflow` | `:CMakeClean` command invocation and install wrappers verified |
| File API, source and target model, `fs_path` | `core_contract_spec`, `configuration_contract_spec`, `file_api_boundaries_spec`, `file_api_corruption_spec`, `stale_file_api_spec`, `build_target_path_spec` | Malformed replies, absolute/relative paths, cache invalidation, `Path` compat verified |
| Compilation database copy/link/none | `cmake_workflow_spec`, `process_regression_spec`, `workflow_regression_spec`, `symlink_replace_spec`, `windows_workflow` | Symlink replacement and spaced paths verified |
| Presets: configure/build/test, include, BOM, env, conditions | `config_preset_build_dir_spec`, `core_contract_spec`, `preset_workflow_spec`, `configuration_contract_spec`, `preset_semantics_spec`, `preset_regex_spec`, `preset_any_of_spec` | Multi-inheritance, env cycles, BOM, and condition evaluators verified |
| Kits, variants, YAML/JSON, directory macros | `core_contract_spec`, `configuration_contract_spec`, `lifecycle_contract_spec`, `integration/cross_toolchain` | Global `cmake_kits_path` and real ARM GCC cross-toolchain verified |
| Environment and wrapper contracts | `core_contract_spec`, `process_regression_spec`, `workflow_regression_spec` | Build/run env inheritance and shell helper quoting verified |
| CTest discovery, labels, selected name, all, preset | `cmake_workflow_spec`, `preset_workflow_spec`, `workflow_regression_spec`, `ctest_contract_spec`, `ctest_multiple_args_spec`, `windows_workflow` | Callback forwarding, `ctest_command`/`cwd`, and malformed JSON fallback verified |
| Session and migration | `core_contract_spec`, `lifecycle_contract_spec`, `session_json_spec`, `session_migration_spec`, `session_collision_spec`, `session_corruption_spec`, `session_restore_spec` | Atomic JSON write, legacy migration, and higher-version non-overwrite verified |
| Result, process, notifications, scratch | `core_contract_spec`, `utils_run_spec`, `process_lifecycle_spec`, `process_regression_spec`, `workflow_continuation_spec`, `integration/optional_plugins` | Once-only completion, progress spinner line matching, timer cleanup, lazy `notify` |
| Quickfix executor and runner | `cmake_workflow_spec`, `process_regression_spec`, `process_lifecycle_spec`, `windows_workflow` | Native `vim.system()` `job.lua` runner and stop verified |
| Toggleterm & Overseer & Vimux | `adapter_contract_spec`, `toggleterm_spec`, `integration/optional_plugins` | Real plugin jobs, stop, lazy imports, and tmux pane stop verified |
| Native Terminal | `adapter_contract_spec`, `native_terminal_spec`, `integration/windows_terminal` | Literal POSIX argv, env script, buffer deletion, and Windows CMD closed-stream recovery verified |
| Settings and Target Settings | `settings_window_spec`, `lifecycle_contract_spec`, `workflow_regression_spec` | Native floating `window.lua`, sandboxed `setfenv` evaluation, popup persistence verified |
| DAP / Quick Debug / Debug Current File | `cmake_workflow_spec`, `workflow_regression_spec`, `workflow_continuation_spec`, `integration/optional_plugins`, `integration/gdb_debug` | Real `nvim-dap` peer and real GDB breakpoint/continue verified |
| LSP configuration & refresh | `cmake_workflow_spec`, `integration/lsp_refresh`, `integration/lsp_native` | Both legacy `:LspRestart` and native `vim.lsp.start` refresh verified |
| Telescope / pickers / virtual text / QuickStart | `cmake_workflow_spec`, `editor_contract_spec`, `quickstart_library_spec`, `quickstart_cpp_library_spec`, `integration/optional_plugins` | O(1) source-target index, repeated `setup()`, QuickStart C/C++ executable/library verified |
| Autocommands & async project switching | `lifecycle_contract_spec`, `async_project_switch_spec`, `disable_regenerate_spec`, `workflow_continuation_spec` | Disable-after-enable, project switch, and stale continuation guards verified |
| Platform and Neovim 0.10+ matrix | Linux (`v0.11.5`, `stable`, `nightly`), `v0.10.4` min probe, Windows (4 shards), macOS (`arm64`) | Covered by required CI workflows (`.github/workflows/main.yml`) |

## Public command inventory

Registration checks live in `public_api_spec.lua`:

| Commands | Behavior evidence |
| --- | --- |
| `CMakeGenerate[!]`, `CMakeBuild[!]` | `workflow_regression_spec`, `cmake_workflow_spec`, `preset_workflow_spec` |
| `CMakeClean`, `CMakeInstall`, `CMakeOpenCache` | `cmake_workflow_spec`, `workflow_regression_spec`, `workflow_continuation_spec` |
| `CMakeRun`, `CMakeQuickRun`, `CMakeQuickBuild`, `CMakeLaunchArgs` | `cmake_workflow_spec`, `workflow_regression_spec` |
| `CMakeBuildCurrentFile`, `CMakeRunCurrentFile`, `CMakeDebugCurrentFile` | `cmake_workflow_spec`, `workflow_regression_spec`, `workflow_continuation_spec` |
| `CMakeDebug`, `CMakeQuickDebug` | `workflow_regression_spec`, `workflow_continuation_spec`, `integration/optional_plugins` |
| `CMakeRunTest` | `cmake_workflow_spec`, `workflow_regression_spec`, `preset_workflow_spec`, `ctest_contract_spec` |
| `CMakeSelectBuildType`, `CMakeSelectKit` | `lifecycle_contract_spec`, `configuration_contract_spec` |
| `CMakeSelectConfigurePreset`, `CMakeSelectBuildPreset`, `CMakeSelectTestPreset` | `preset_workflow_spec` |
| `CMakeSelectBuildTarget`, `CMakeSelectLaunchTarget` | `cmake_workflow_spec`, `workflow_regression_spec` |
| `CMakeSelectCwd`, `CMakeSelectBuildDir` | `lifecycle_contract_spec` |
| `CMakeOpenExecutor`, `CMakeOpenRunner`, `CMakeCloseExecutor`, `CMakeCloseRunner`, `CMakeStopExecutor`, `CMakeStopRunner` | `lifecycle_contract_spec`, `utils_run_spec` |
| `CMakeSettings`, `CMakeTargetSettings` | `lifecycle_contract_spec`, `workflow_regression_spec`, `settings_window_spec` |
| `CMakeQuickStart` | `editor_contract_spec`, `quickstart_library_spec`, `quickstart_cpp_library_spec` |
| `CMakeShowTargetFiles` | `cmake_workflow_spec`, `workflow_continuation_spec`, `integration/optional_plugins` |
