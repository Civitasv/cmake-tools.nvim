# v2 regression matrix

Baseline: v1 master 9b6b06f8. This is a living coverage inventory, not a claim
of complete coverage. "Added" means a test exists, not that CI passed. "Gap"
means more evidence is needed before the refactor gate can open.

| Feature / contract | Executable evidence in this PR | Remaining gap |
| --- | --- | --- |
| setup and command registration | public_api_spec.lua, lifecycle_contract_spec.lua | actual lazy manager, optional plugin command |
| configure, build, automatic configure | cmake_workflow_spec.lua, preset_workflow_spec.lua, workflow_regression_spec.lua | cancellation during a running configure |
| run and launch target | cmake_workflow_spec.lua, workflow_regression_spec.lua | selected-target auto-configure failure, stop running target |
| clean and install | cmake_workflow_spec.lua, workflow_regression_spec.lua (bang configure/build) | clean before configure, install wrapper, multi-config install |
| File API, source and target model | cmake_workflow_spec.lua, configuration_contract_spec.lua, workflow_regression_spec.lua | malformed/stale reply, build target path Red, preset config Red |
| compilation database actions | cmake_workflow_spec.lua, process_regression_spec.lua, workflow_regression_spec.lua | link replacement, native LSP refresh, Windows symlink |
| configure/build/test presets | config_preset_build_dir_spec.lua, core_contract_spec.lua, preset_workflow_spec.lua, configuration_contract_spec.lua | remaining condition operators, version semantics, configuration switching |
| kits and variants | core_contract_spec.lua, configuration_contract_spec.lua, lifecycle_contract_spec.lua | real cross compiler and shell env script |
| environment inheritance | core_contract_spec.lua, process_regression_spec.lua, workflow_regression_spec.lua | shell scripts and backend parity |
| CTest discovery and labels | cmake_workflow_spec.lua, core_contract_spec.lua | name execution, preset, failure |
| Session | core_contract_spec.lua, lifecycle_contract_spec.lua, session_migration_spec.lua | collision, corruption and #414 Red |
| Result and wrapper arguments | core_contract_spec.lua, workflow_regression_spec.lua, process_regression_spec.lua | all error paths, reentrancy, cancellation |
| Quickfix executor/runner | cmake_workflow_spec.lua, process_regression_spec.lua | stop, compiler diagnostics, output encoding |
| Toggleterm | toggleterm_spec.lua | real plugin, cancellation, stream and error behavior |
| Terminal | adapter_contract_spec.lua, native_terminal_spec.lua | windows/tabs, cancellation, shell aliases, Windows shell |
| Overseer | adapter_contract_spec.lua (fake Overseer boundary) | actual plugin, job lifecycle and shell environment |
| Vimux | adapter_contract_spec.lua (command preparation) | actual tmux, task lifecycle |
| Settings window | settings_window_spec.lua, lifecycle_contract_spec.lua, workflow_regression_spec.lua | invalid input and cancellation |
| Notifications and scratch | utils_run_spec.lua, process_regression_spec.lua | real notify lifecycle, reopen scratch after deletion |
| DAP | cmake_workflow_spec.lua, workflow_regression_spec.lua (fake DAP boundary, real build failure) | real debugger, quick/current-file variants |
| Telescope / pickers | cmake_workflow_spec.lua (fake Telescope boundary and real targets) | real picker, cancellation |
| Autocommands / lifecycle | lifecycle_contract_spec.lua, workflow_regression_spec.lua | disabled mode after reconfiguration, concurrent project switch |
| Virtual text / source hints | editor_contract_spec.lua | autocommand behavior, large-project performance |
| QuickStart | editor_contract_spec.lua (C executable) | C++ and library templates, cancellation, existing project |
| current-file commands | cmake_workflow_spec.lua (real source mapping, fake workflow dispatch) | debug, multiple targets, no target |
| platform and Neovim compatibility | Linux CI lanes | Windows, macOS, minimum supported version, nightly |

## Known failures (not compatibility requirements)

- #414: saved build directory is not restored when base settings are unchanged.
- #399: Multi-Config launch can use a different configuration from the build.
- #412 / #381: LSP integration and compile database refresh on newer Neovim.
- #330: Quickfix compiler diagnostics.
- #384: Plenary dependency lifecycle.

Add executable reproductions with fixes, never assert the buggy result as a
permanent contract. No production refactor until gaps are closed or reviewed
exceptions are recorded with scope and evidence. The inventory should be
expanded when new existing behavior is discovered.

See [historical regressions](history-regressions.md) for issue provenance and
[known defects](known-defects.md) for executable Red reproductions. These are
not complete coverage or permission to start the production refactor.
