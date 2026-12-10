# v2 regression matrix

Baseline: v1 master 9b6b06f8. This is a living coverage inventory, not a claim
of complete coverage. "Added" means a test exists, not that CI passed. "Gap"
means more evidence is needed before the refactor gate can open.

| Feature / contract | Executable evidence in this PR | Remaining gap |
| --- | --- | --- |
| setup and command registration | public_api_spec.lua | setup variants, lazy loading, command bang/nargs |
| configure, build, automatic configure | cmake_workflow_spec.lua | preset workflow, failed/cancelled configure |
| run and launch target | cmake_workflow_spec.lua | interactive selection, quick run, explicit args, errors |
| clean and install | cmake_workflow_spec.lua | clean before configure, wrappers, multi-config install |
| File API, source and target model | cmake_workflow_spec.lua | malformed/stale reply, multiple configs, absolute artifacts |
| compilation database copy | cmake_workflow_spec.lua | symlink, none, native LSP refresh |
| configure/build/test presets | config_preset_build_dir_spec.lua, core_contract_spec.lua | include graphs, conditions, inheritance, workflow, environment, version semantics |
| kits and variants | core_contract_spec.lua | YAML/custom combinations, cross compilation, quoting |
| environment inheritance | core_contract_spec.lua | shell scripts and backend parity |
| CTest discovery and labels | cmake_workflow_spec.lua, core_contract_spec.lua | command picker, label/name execution, preset, failure |
| Session | core_contract_spec.lua | real save/load, migration, project switch, collision and corruption |
| Result and wrapper arguments | core_contract_spec.lua | all error paths and exactly-once callbacks |
| Quickfix executor/runner | cmake_workflow_spec.lua | stop, failure diagnostics, output encoding |
| Toggleterm | toggleterm_spec.lua | real plugin, cancellation, stream and error behavior |
| Terminal | public_api_spec.lua (interface only) | actual terminal, windows/tabs, job lifecycle |
| Overseer | public_api_spec.lua (interface only) | actual plugin, failure, stop, env |
| Vimux | public_api_spec.lua (interface only) | actual tmux, task lifecycle |
| Settings window | settings_window_spec.lua | target/base options, cancellation, invalid input |
| Notifications | utils_run_spec.lua | execute failure, output and scratch logs |
| DAP | public_api_spec.lua (API presence) | actual config, launch args, late load, failure |
| Telescope / pickers | Gap | picker contracts, cancellation, target selection |
| Autocommands / lifecycle | Gap | regenerate-on-save, CWD changes, project isolation |
| Virtual text / source hints | Gap | target hints, large-project performance |
| QuickStart | Gap | C/C++ executable/library template generation |
| current-file commands | public_api_spec.lua (API presence) | source mapping, build/run/debug |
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
