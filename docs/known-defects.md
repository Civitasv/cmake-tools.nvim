# Known defects and Red tests

These are **expected correct behavior** tests that fail against the baseline
production code. They are not assertions of faulty behavior. They are excluded
from the normal green discovery pattern (`*_spec.lua`) and must be explicitly
run before fixing each defect, then renamed to `*_spec.lua` and promoted into
normal CI. No broad refactor may begin with undisclosed regressions.

| Contract | Red reproduction | Status |
| --- | --- | --- |
| Selected build target list resolves its artifact | tests/known_failures/build_target_path_repro.lua | Real integration observed exception in CI on both versions, #418 run 48537901070; isolated Red verified |
| Restore resolved directory even without dirty base settings (#414) | tests/known_failures/session_restore_repro.lua | Known issue, Red verified |
| Respect build preset configuration for Ninja Multi-Config default configurations (#399) | tests/known_failures/multi_config_repro.lua | Known issue, Red verified |

Run each independently (nonzero expected before the fix, zero required after):
```sh
make deps/plenary.nvim
./scripts/test tests/known_failures/build_target_path_repro.lua
./scripts/test tests/known_failures/session_restore_repro.lua
./scripts/test tests/known_failures/multi_config_repro.lua
```

Additional executable Reds are tracked: `preset_any_of_repro.lua` (all
conditions false must disable the preset), and `quickstart_library_repro.lua`
(the generated C library must configure using real CMake), and
`run_unconfigured_repro.lua` (a selected launch target must actually build and
run after automatic configure, not just return configure success).

`./scripts/test-known-defects` checks each failure's explicit marker and
requires one failed assertion, zero unexpected errors, and zero passes. A
separate CI lane verifies Red evidence; it is not a feature pass or a waiver.

Additional source findings still need executable reproductions:
- Autocommand disabling after a previously enabled setup may retain an existing
  BufWritePre handler.
- Remaining known issues #412, #381, #330 need reproductions on supported hosts.

Never claim the separate Red tests are passing or use generic expected-failure
wrappers that could hide an unrelated crash. Record actual evidence in PRs.

All six listed Red tests were verified with the specific failure markers in
[CI run 48539687516](https://github.com/Civitasv/cmake-tools.nvim/actions/runs/48539687516)
using Neovim 0.11.5. No production fix was made in this PR.
