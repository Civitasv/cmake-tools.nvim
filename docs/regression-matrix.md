# v2 regression matrix

## Current verification versus historical evidence

At commit `527cc21f`, [run 48547043976](https://github.com/Civitasv/cmake-tools.nvim/actions/runs/48547043976)
completed with 13 successful jobs and two failures: Linux stable failed before
testing (APT package discovery); Windows shard 1 failed the native cmd terminal
completion contract. The other Windows shards, macOS, Linux 0.11.5/nightly,
format, real optional plugins, real debugger, ARM, both LSP lanes, and minimum
version probes passed. The branch is not fully green. The 37 regular suites
are an inventory, not a coverage percentage. Subsequent fixes require fresh CI.

The table below records historical v1 Red labels and outstanding obligations,
not assertions that a promoted regression is still failing today. See
[known defects](known-defects.md) for the promoted tests and
[v2 architecture specification](v2-architecture.md) for the gates.

**Fix batch:** All 19 recorded Red contracts have been promoted to mandatory passing tests. The historical baseline evidence below describes v1, not the current fix status. Full CI must confirm the fix batch before the gate opens.

Baseline production code: v1 master `9b6b06f8`.
Verified test commit: `02405726`, [PR CI run 48539687516](https://github.com/Civitasv/cmake-tools.nvim/actions/runs/48539687516).
All seven jobs passed: 69 regular tests in 16 suites on each of three
Linux/macOS lanes, six real optional-plugin tests, one Windows workflow
test, six specifically verified baseline Reds, and formatting.
This is broad functional coverage, **not** exhaustive regression coverage.

Additional evidence: [run 48542590937](https://github.com/Civitasv/cmake-tools.nvim/actions/runs/48542590937) at `7fb00822` confirmed 86 regular tests in 20 suites on Linux 0.11.5/stable/nightly and macOS stable, seven real optional-plugin tests, actual GDB breakpoint/continue, legacy LSP restart, a real ARM cross-compiled library, and 18 specific baseline Reds plus the 0.7.2 version-specific Red (19 unique). Full Windows coverage is now executed, but is RED on existing path/autocmd defects and terminal initialization; it is not a green baseline. The previous Windows native workflow smoke passes. The Windows source and autocmd failures now have focused reproductions in `tests/integration/windows_path_repros.lua`. They remain normal failing tests on Windows, not waived. The subsequent fixture and formatting changes require their own CI evidence.
The last column is a list of remaining obligations, not an implicit waiver.

| Current feature / contract | Executable evidence (passing unless marked Red) | Remaining obligation |
| --- | --- | --- |
| Setup, commands, public API and getters | public_api_spec, lifecycle_contract_spec, workflow_regression_spec | actual lazy manager, every getter edge case |
| Configure, build, automatic configure | cmake_workflow_spec, preset_workflow_spec, workflow_regression_spec | process_lifecycle_spec (active executor rejection and stop); no-op clean Red; actual configure cancellation now verified |
| Quick Build / Run, target selection | cmake_workflow_spec, workflow_regression_spec | workflow_regression_spec (quick build picker success, ambiguous source target); quick run picker success remains |
| Run, launch args, working directory, wrapper | cmake_workflow_spec, workflow_regression_spec | automatic configure-run Red, selected target process cancellation |
| Clean, Install, bang commands, cache editor | cmake_workflow_spec, workflow_regression_spec, windows_workflow | install wrapper now verified; multi-config install remains |
| File API, source and target model | cmake_workflow_spec, configuration_contract_spec, workflow_regression_spec | file_api_boundaries_spec; malformed/stale replies Red, target path Red, config selection Red |
| Compilation database copy/link/none | cmake_workflow_spec, process_regression_spec, workflow_regression_spec, windows_workflow | link replacement Red; legacy LSP client verified; native LSP Red; Windows symlink verification pending |
| Presets: configure/build/test, include, inheritance, BOM, env, conditions | config_preset_build_dir_spec, core_contract_spec, preset_workflow_spec, configuration_contract_spec | preset_semantics_spec (conditions, multiple inheritance, env cycles); regex and anyOf Red; CMake version semantics remain |
| Kits, variants, YAML/JSON, directory macros | core_contract_spec, configuration_contract_spec, lifecycle_contract_spec | integration/cross_toolchain (actual ARM GCC library); other compiler/shell permutations remain |
| Environment and wrapper contracts | core_contract_spec, process_regression_spec, workflow_regression_spec | native terminal env setup tested; backend parity and other shells remain |
| CTest discovery, labels, selected name, all, preset, failure | cmake_workflow_spec, preset_workflow_spec, workflow_regression_spec, windows_workflow | ctest_contract_spec (single extra arg); multiple CLI args Red; failure/cancelled discovery and full Windows verification remain |
| Session and migration | core_contract_spec, lifecycle_contract_spec, session_migration_spec | session override merge verified; collision, corruption, restore Red |
| Result and callback errors | core_contract_spec, workflow_regression_spec, process_regression_spec | process_lifecycle_spec and native/optional adapter stop; remaining callback failure paths and runner/executor isolation |
| Quickfix executor and runner | cmake_workflow_spec, process_regression_spec, windows_workflow | stop verified in process_lifecycle_spec; compiler diagnostics, encoding remain |
| Toggleterm | toggleterm_spec, integration/optional_plugins (real jobs) | stop verified with real plugin; stream and window/tab permutations remain |
| Native Terminal | adapter_contract_spec, native_terminal_spec (real shell jobs) | stop and env setup verified; windows/tabs, aliases, Windows shell verification remain |
| Overseer | adapter_contract_spec, integration/optional_plugins (real tasks) | cancellation verified; shell env script support remains |
| Vimux | adapter_contract_spec, integration/optional_plugins (real tmux) | real tmux stop verified; exit/output completion limitations remain |
| Settings and Target Settings | settings_window_spec, lifecycle_contract_spec, workflow_regression_spec | cancellation and invalid target input |
| Notifications and scratch | utils_run_spec, process_regression_spec, integration/optional_plugins (real notify history) | spinner updates/replacement, scratch reopen after deletion |
| DAP / Quick Debug / Debug Current File | cmake_workflow_spec, workflow_regression_spec, integration/optional_plugins (real nvim-dap with deterministic protocol peer) | integration/gdb_debug (real breakpoint and continue); ambiguous source target tested for Run; DAP variants remain |
| LSP configuration | cmake_workflow_spec (clangd/ccls config) | integration/lsp_refresh (real attached client, legacy command); native refresh Red (#412); #381 real cross-config refresh remains |
| Telescope / source and target pickers | cmake_workflow_spec, integration/optional_plugins (real picker) | selection actions, cancellation |
| Autocommands / project entry and source/build directory changes | lifecycle_contract_spec, workflow_regression_spec | disable-after-enable and async project switch both independently verified Red |
| Virtual text / source hints | editor_contract_spec | workflow_regression_spec (real cursor event); large-project performance remains |
| QuickStart | editor_contract_spec (C/C++, real C++ build, cancel, no overwrite) | C and C++ library generation separately verified Red |
| Current-file commands | cmake_workflow_spec, workflow_regression_spec | run ambiguity/missing/cancel verified; build/debug ambiguity remain |
| Platform and Neovim compatibility | full suite on Linux 0.11.5/stable, macOS stable; Windows smoke; pinned real plugins on Linux | nightly full suite passed; 0.7 initialization passes/copy Red; full Windows and shell/compiler permutations remain |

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

## Scoped extraction evidence

At 3f13a1fa, [run 48552539114](https://github.com/Civitasv/cmake-tools.nvim/actions/runs/48552539114)
passed all validation lanes except native Windows shard 1 (cmd terminal).
The aggregate ci-required check correctly failed. The maintainer requested
starting scoped architecture extraction; the Windows regression is not waived.
Existing lifecycle, async project switch, process lifecycle, process regression,
utils_run and real integration suites remain mandatory for the extraction.

Project/Process: see run 48557947973 at 8752f0dd for verified Red evidence
(utils_run_spec and workflow_continuation_spec). Green changes submitted;
all ordinary/real integration lanes remain required, Windows terminal not waived.

Debug/CTest and synchronous backend startup: verified Reds in run 48559107705
(job 149196359623) and corrected debug fixture in run 48559339399 (job
149197195229). Green changes submitted, CI required; no tests relaxed.

Shared backend ownership, Overseer creation failure and stale quick-build:
verified Reds in 48562314638 (nightly job 149207693308). Green changes submitted;
the preceding Debug/CTest/startup contracts passed in 48559627727.

File API target boundaries: verified four Reds in 48572536019 (stable job
149244180526), then submitted extraction/fix preserving Config methods.
Prior shared adapter tests passed in 48562635073; format corrected in
f5b97a9d. ARM dependency availability and Windows terminal remain tracked.

File API recovery: 340f26a1 shadowed Lua type(); 3550403f restored the four
earlier File API contracts and Linux integration lanes in 48574480962.
Path/cache/picker Reds verified in 48574787239 (stable job 149252579289);
Green attempt preserves public interfaces and all existing tests.

Workflow extraction: 93247a2d / 48575149820 confirmed the preceding four
File API path/cache/picker contracts green. Existing clean, install, CTest,
preset, async continuation and public API characterization tests retained
for the scoped workflow.lua extraction. GDB setup cancellation and native
Windows terminal remain mandatory checks.

Core workflow extraction uses 0f22ea91 / 48577069236 as characterization
evidence (14/15 validation lanes, native Windows terminal only failure).
Public API, real workflow, preset, async and DAP tests remain unchanged.

Core workflow extraction: 48578365457 green Linux, GDB, ARM and optional
plugin lanes; format corrected. Editor repeated setup Red 48578563114
(job 149265804994); session three Reds 48578835452 (job 149266686943)
and unknown version rejection characterization. Green submitted; all
existing tests remain mandatory.

Terminal shell literal arguments and terminal destruction Reds verified
in 48579489601 (Linux 0.11.5 job 149269139797). Windows prompt readiness
is a hypothesis, not proof; keep the original Windows terminal test.

Performance/refresh: c2e99204 / 48580176248 (Linux 0.11.5 job
149271764492) verified external publication and lazy import Reds.
Windows closed-stream failure confirmed in 48579852428, job 149270580981.

Windows CMD closed-stream recovery attempt: same existing Windows
integration contract, no skip or assertion relaxation.

Latest code evidence: 7d1e8993 / 48580892270, Linux 0.11.5 132 tests in
39 suites and original Windows terminal contract passed (job 149274305806).
The updated [acceptance review](v2-acceptance.md) tracks remaining gates.
