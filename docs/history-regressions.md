# Historical regression inventory

Reviewed the repository's five GitHub issue-list pages (216 issues excluding
pull requests, open and closed). The current source and documented features,
not the issue list, define the regression surface. Selected issue bodies were
read for concrete reproductions. Issue references belong here, not test names.

| Historical issue(s) | Behavior to preserve | Test evidence / remaining work |
| --- | --- | --- |
| #415, #218, #153 | Release job state before the next task, report exit | toggleterm_spec; native_terminal_spec covers actual terminal failure |
| #388 | Modified unnamed buffers must not prevent CMake | process_regression_spec |
| #403, #376, #382, #213, #32, #238 | Paths with spaces, database copy/link, correct artifact | process_regression_spec, cmake_workflow_spec; Windows and link replacement remain |
| #371, #364, #305, #30 | Environment include, BOM, conditions, includes | configuration_contract_spec |
| #333, #325, #313, #227, #148 | Optional build presets, preset targets and association | preset_workflow_spec; no-build and switching scenarios now covered |
| #397, #323, #162, #112, #164 | Settings arrays and defaults preserved | lifecycle_contract_spec; migration covered by session_migration_spec; dirty overrides need expansion |
| #401, #124, #169, #133 | Project change and enter event | lifecycle_contract_spec |
| #321, #261, #249, #23 | Specific target and backend flag ordering | cmake_workflow_spec; workflow_regression_spec covers multi-target isolation and real native flags |
| #394, #284, #100, #90, #339 | Wrapper, arguments, environment and launch cwd | core_contract_spec, process_regression_spec; workflow_regression_spec covers real launch contract |
| #212, #345, #341, #195 | CTest discovery and arguments | cmake_workflow_spec, preset_workflow_spec; Windows discovery covered; selected/all failure covered by workflow_regression_spec |
| #179, #176, #154, #142, #95 | Kit and variant macros, defaults, global kits | configuration_contract_spec, lifecycle_contract_spec |
| #409, #386, #211 | Command registration and lazy loading | public_api_spec; actual lazy manager remains |
| #199, #198, #248, #174 | Scratch buffer lifecycle and output | process_regression_spec; reopen after deletion remains |
| #366 | Notification spinner cleanup | utils_run_spec |
| #322 | Failed build must prevent debug launch | workflow_regression_spec |
| #385 | Bang configure removes old cache | workflow_regression_spec |
| #114, #75 | Regenerate-on-save and disabled mode | workflow_regression_spec; disable-after-enable remains |
| #281, #266 | Current-file mapping | cmake_workflow_spec; ambiguous and missing targets remain |
| #414, #399, #412, #381, #330 | Known open defects | record expected correct behavior; reproduce separately before fixes |

Closed does not mean fixed on every platform. Do not freeze a known defect
as an expected result. Newly discovered failures require a reproduction and
maintainer-reviewed disposition before broad refactoring.
