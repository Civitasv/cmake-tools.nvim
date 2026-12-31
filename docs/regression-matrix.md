# Regression matrix

All core suites run in isolated temporary `HOME`/`XDG_*` directories via the
zero-dependency built-in runner (`tests/runner.lua`) with a 90s suite timeout.

## Feature and contract coverage

| Feature / contract | Executable evidence | Remaining / platform notes |
| --- | --- | --- |
| Setup, commands, public API, zero plenary | `public_api_spec`, `lifecycle_contract_spec`, `workflow_regression_spec`, `quickstart_templates_spec` | Lazy command registration verified. Repeated setup clears optional paths (`cmake_kits_path`, `cmake_quickstart_template_dir`) |
| Configure, build, automatic configure | `cmake_workflow_spec`, `preset_workflow_spec`, `workflow_regression_spec`, `build_all_target_spec`, `process_lifecycle_spec`, `windows_workflow` | Active executor rejection, stop, real configure cancellation, and cross-generator synthetic `"all"` target resolution (omitting `--target`, targeted preset override, multi-target mapping, and Visual Studio / Ninja / Ninja Multi-Config builds) verified |
| Quick Build / Run, target selection | `cmake_workflow_spec`, `workflow_regression_spec`, `workflow_continuation_spec` | Picker selection, cancellation, and project-switch guards verified |
| Run, launch args, working directory, wrapper | `cmake_workflow_spec`, `workflow_regression_spec`, `run_unconfigured_spec`, `preset_workflow_spec` | In-source queries, targetless preset arguments, target args/env overrides and wrapper boundaries verified |
| Clean, Install, bang commands, cache editor | `cmake_workflow_spec`, `workflow_regression_spec`, `clean_unconfigured_spec`, `windows_workflow` | `:CMakeClean` command invocation and install wrappers verified |
| File API, source and target model, `fs_path` | `core_contract_spec`, `configuration_contract_spec`, `file_api_boundaries_spec`, `file_api_corruption_spec`, `stale_file_api_spec`, `build_target_path_spec`, `build_all_target_spec` | Invalid reply caching and recovery, map/error returns, File API generator metadata with `CMakeCache.txt` fallback, synthetic `"all"` target validation, source case, multi-dimensional variant and case-insensitive configuration matching, `Path` compat verified |
| Compilation database copy/link/none | `cmake_workflow_spec`, `process_regression_spec`, `workflow_regression_spec`, `symlink_replace_spec`, `windows_workflow` | Self-link protection, symlink replacement and spaced paths verified |
| Presets: configure/build/test, include, BOM, env, conditions | `config_preset_build_dir_spec`, `config_preset_build_type_spec`, `multi_config_spec`, `core_contract_spec`, `preset_workflow_spec`, `configuration_contract_spec`, `preset_semantics_spec`, `preset_regex_spec`, `preset_any_of_spec` | Multi-inheritance (configure, build, test presets and cycle guards), preset vs manual build target preservation, implicit multi-config build types, real Ninja Multi-Config run, env cycles, BOM, and condition evaluators verified |
| Kits, kit scanning, variants, YAML/JSON, directory macros | `core_contract_spec`, `configuration_contract_spec`, `lifecycle_contract_spec`, `scanner_spec`, `integration/cross_toolchain` | Global kits path, missing kits file guard, async GCC/Clang/Apple Clang/cross/Windows `.exe` scanning, lossless custom kit merge, atomic JSON write, and real ARM GCC cross-toolchain verified |
| Environment and wrapper contracts | `core_contract_spec`, `process_regression_spec`, `workflow_regression_spec` | Build/run env inheritance and shell helper quoting verified |
| CTest discovery, labels, selected name, all, preset, extra args | `cmake_workflow_spec`, `preset_workflow_spec`, `workflow_regression_spec`, `config_spec`, `ctest_spec`, `ctest_contract_spec`, `ctest_multiple_args_spec`, `workflow_continuation_spec`, `windows_workflow` | Empty discovery and cancellation callbacks, `ctest_command`/`cwd`, `ctest_extra_args` ordering/isolation/session/settings persistence, and malformed JSON fallback verified |
| Session and migration | `core_contract_spec`, `lifecycle_contract_spec`, `session_json_spec`, `session_migration_spec`, `session_collision_spec`, `session_corruption_spec`, `session_restore_spec` | Nested source roots, non-CMake exit/cd no-op save, absolute build path spelling and native File API joins, string target normalization, atomic JSON write, legacy migration, and higher-version non-overwrite verified |
| Result, process, notifications, scratch | `core_contract_spec`, `utils_run_spec`, `process_lifecycle_spec`, `process_regression_spec`, `workflow_continuation_spec`, `integration/optional_plugins` | Once-only completion, progress spinner line matching, timer cleanup, lazy `notify` |
| Quickfix executor and runner | `cmake_workflow_spec`, `process_regression_spec`, `process_lifecycle_spec`, `quickfix_spec`, `windows_workflow` | Native `vim.system()` `job.lua` runner, stop, ANSI stripping, local `efm`, multiline/`%D`/`%X` parsing, and `qf_id` isolation verified |
| Toggleterm & Overseer & Vimux | `adapter_contract_spec`, `toggleterm_spec`, `integration/optional_plugins` | Real plugin jobs, stop, lazy imports, and tmux pane stop verified |
| Native Terminal | `adapter_contract_spec`, `native_terminal_spec`, `integration/windows_terminal` | Trap-based POSIX Ctrl-C, builtin-wait lock retention, PTY closure, reentrant stop and post-stop show/close for pending commands, literal POSIX argv, Ninja kit environment, env script, buffer deletion, and Windows CMD closed-stream recovery verified |
| Settings and Target Settings | `settings_window_spec`, `lifecycle_contract_spec`, `workflow_regression_spec` | Native floating `window.lua`, sandboxed `setfenv` evaluation, popup persistence and stale window rejection verified |
| DAP / Quick Debug / Debug Current File | `cmake_workflow_spec`, `workflow_regression_spec`, `workflow_continuation_spec`, `integration/optional_plugins`, `integration/gdb_debug` | Missing model retry bound, dispatch callback, real `nvim-dap` peer and real GDB breakpoint/continue verified |
| LSP configuration & refresh | `cmake_workflow_spec`, `editor_contract_spec`, `integration/lsp_refresh`, `integration/lsp_native` | Auto-detection for `clangd`/`ccls` without legacy hooks, functional `cmd` and detached client refresh, repeated `setup()` reset, ancestor root matching, and sibling workspace exclusion verified across legacy `:LspRestart` and native `vim.lsp.start` |
| Telescope / pickers / virtual text / QuickStart | `cmake_workflow_spec`, `editor_contract_spec`, `quickstart_library_spec`, `quickstart_cpp_library_spec`, `quickstart_templates_spec`, `integration/optional_plugins` | O(1) source-target index, repeated `setup()`, QuickStart C/C++ executable/library, per-file custom template overrides/fallback and `~` expansion, delayed directory changes and existing source protection |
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
| `CMakeSelectBuildType`, `CMakeSelectKit`, `CMakeScanForKits` | `lifecycle_contract_spec`, `configuration_contract_spec`, `scanner_spec` |
| `CMakeSelectConfigurePreset`, `CMakeSelectBuildPreset`, `CMakeSelectTestPreset` | `preset_workflow_spec` |
| `CMakeSelectBuildTarget`, `CMakeSelectLaunchTarget` | `cmake_workflow_spec`, `workflow_regression_spec` |
| `CMakeSelectCwd`, `CMakeSelectBuildDir` | `lifecycle_contract_spec` |
| `CMakeOpenExecutor`, `CMakeOpenRunner`, `CMakeCloseExecutor`, `CMakeCloseRunner`, `CMakeStopExecutor`, `CMakeStopRunner` | `lifecycle_contract_spec`, `utils_run_spec` |
| `CMakeSettings`, `CMakeTargetSettings` | `lifecycle_contract_spec`, `workflow_regression_spec`, `settings_window_spec` |
| `CMakeQuickStart` | `editor_contract_spec`, `quickstart_library_spec`, `quickstart_cpp_library_spec`, `quickstart_templates_spec` |
| `CMakeShowTargetFiles` | `cmake_workflow_spec`, `workflow_continuation_spec`, `integration/optional_plugins` |
