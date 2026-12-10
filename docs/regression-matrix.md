# v2 regression matrix

Baseline production code: v1 master `9b6b06f8`.
Verified test commit: `02405726`, [PR CI run 48539687516](https://github.com/Civitasv/cmake-tools.nvim/actions/runs/48539687516).
All seven jobs passed: 69 regular tests in 16 suites on each of three
Linux/macOS lanes, six real optional-plugin tests, one Windows workflow
test, six specifically verified baseline Reds, and formatting.
This is broad functional coverage, **not** exhaustive regression coverage.
The last column is a list of remaining obligations, not an implicit waiver.

| Current feature / contract | Executable evidence (passing unless marked Red) | Remaining obligation |
| --- | --- | --- |
| Setup, commands, public API and getters | public_api_spec, lifecycle_contract_spec, workflow_regression_spec | actual lazy manager, every getter edge case |
| Configure, build, automatic configure | cmake_workflow_spec, preset_workflow_spec, workflow_regression_spec | cancellation during configure, clean before configure |
| Quick Build / Run, target selection | cmake_workflow_spec, workflow_regression_spec | picker success without explicit argument, multiple targets |
| Run, launch args, working directory, wrapper | cmake_workflow_spec, workflow_regression_spec | automatic configure-run Red, selected target process cancellation |
| Clean, Install, bang commands, cache editor | cmake_workflow_spec, workflow_regression_spec, windows_workflow | install wrapper, multi-config install |
| File API, source and target model | cmake_workflow_spec, configuration_contract_spec, workflow_regression_spec | malformed/stale replies, target path Red, config selection Red |
| Compilation database copy/link/none | cmake_workflow_spec, process_regression_spec, workflow_regression_spec, windows_workflow | link replacement, Windows symlink, native LSP refresh |
| Presets: configure/build/test, include, inheritance, BOM, env, conditions | config_preset_build_dir_spec, core_contract_spec, preset_workflow_spec, configuration_contract_spec | remaining condition operators and version semantics; anyOf Red |
| Kits, variants, YAML/JSON, directory macros | core_contract_spec, configuration_contract_spec, lifecycle_contract_spec | actual cross compiler and shell env script |
| Environment and wrapper contracts | core_contract_spec, process_regression_spec, workflow_regression_spec | shell scripts and backend parity |
| CTest discovery, labels, selected name, all, preset, failure | cmake_workflow_spec, preset_workflow_spec, workflow_regression_spec, windows_workflow | extra CLI args, failure/cancelled discovery, Windows execution |
| Session and migration | core_contract_spec, lifecycle_contract_spec, session_migration_spec | collision, corruption, restore Red |
| Result and callback errors | core_contract_spec, workflow_regression_spec, process_regression_spec | exactly-once for all exits, reentrancy, cancellation |
| Quickfix executor and runner | cmake_workflow_spec, process_regression_spec, windows_workflow | stop, compiler diagnostics, output encoding |
| Toggleterm | toggleterm_spec, integration/optional_plugins (real jobs) | stop, stream, real window/tab behavior |
| Native Terminal | adapter_contract_spec, native_terminal_spec (real shell jobs) | stop, windows/tabs, aliases, Windows shells |
| Overseer | adapter_contract_spec, integration/optional_plugins (real tasks) | cancellation and shell environment |
| Vimux | adapter_contract_spec, integration/optional_plugins (real tmux) | stop and output/exit semantics |
| Settings and Target Settings | settings_window_spec, lifecycle_contract_spec, workflow_regression_spec | cancellation and invalid target input |
| Notifications and scratch | utils_run_spec, process_regression_spec, integration/optional_plugins (real notify history) | spinner updates/replacement, scratch reopen after deletion |
| DAP / Quick Debug / Debug Current File | cmake_workflow_spec, workflow_regression_spec, integration/optional_plugins (real nvim-dap with deterministic protocol peer) | actual debugger session/breakpoints, ambiguous source targets |
| LSP configuration | cmake_workflow_spec (clangd/ccls config) | native LSP client restart/refresh (#412/#381) |
| Telescope / source and target pickers | cmake_workflow_spec, integration/optional_plugins (real picker) | selection actions, cancellation |
| Autocommands / project entry and source/build directory changes | lifecycle_contract_spec, workflow_regression_spec | disable-after-enable, project switch during async jobs |
| Virtual text / source hints | editor_contract_spec | actual cursor events and large-project performance |
| QuickStart | editor_contract_spec (C/C++, real C++ build, cancel, no overwrite) | library generation Red; C++ library-specific reproduction |
| Current-file commands | cmake_workflow_spec, workflow_regression_spec | ambiguous/missing targets |
| Platform and Neovim compatibility | full suite on Linux 0.11.5/stable, macOS stable; Windows smoke; pinned real plugins on Linux | full Windows suite, declared legacy versions, nightly, shell/compiler matrix |

## Public command inventory

Registration checks live in public_api_spec. The table maps each existing
command (grouped only when behavior is shared) to its behavioral evidence.
Optional commands are covered by their real-plugin integration when possible.

| Commands | Behavior evidence |
| --- | --- |
| CMakeGenerate[!], CMakeBuild[!] | workflow_regression_spec, cmake_workflow_spec, preset_workflow_spec |
| CMakeClean, CMakeInstall, CMakeOpenCache | cmake_workflow_spec, workflow_regression_spec |
| CMakeRun, CMakeQuickRun, CMakeQuickBuild, CMakeLaunchArgs | cmake_workflow_spec, workflow_regression_spec |
| CMakeBuildCurrentFile, CMakeRunCurrentFile, CMakeDebugCurrentFile | cmake_workflow_spec, workflow_regression_spec |
| CMakeDebug, CMakeQuickDebug | workflow_regression_spec, integration/optional_plugins |
| CMakeRunTest | cmake_workflow_spec, workflow_regression_spec, preset_workflow_spec |
| CMakeSelectBuildType, CMakeSelectKit | lifecycle_contract_spec, configuration_contract_spec |
| CMakeSelectConfigurePreset, CMakeSelectBuildPreset, CMakeSelectTestPreset | preset_workflow_spec |
| CMakeSelectBuildTarget, CMakeSelectLaunchTarget | cmake_workflow_spec, workflow_regression_spec |
| CMakeSelectCwd, CMakeSelectBuildDir | lifecycle_contract_spec |
| CMakeOpenExecutor, CMakeOpenRunner, CMakeCloseExecutor, CMakeCloseRunner, CMakeStopExecutor, CMakeStopRunner | lifecycle_contract_spec (public dispatch); real backend cancellation still open |
| CMakeSettings, CMakeTargetSettings | lifecycle_contract_spec, workflow_regression_spec, settings_window_spec |
| CMakeQuickStart | editor_contract_spec, known_failures/quickstart_library_repro (Red) |
| CMakeShowTargetFiles | cmake_workflow_spec (dispatch), integration/optional_plugins (Telescope extension) |

## Refactor gate

See [historical regressions](history-regressions.md) for Issue provenance and
[known defects](known-defects.md) for exact executable Red reproductions.
Known defects are not compatibility requirements. A Red-lane success means
the expected failure was reproduced, not that the feature works.
The production refactor gate remains closed until remaining obligations
are covered or the maintainer explicitly reviews scoped exceptions.
