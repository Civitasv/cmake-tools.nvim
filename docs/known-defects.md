# Known defects and Red tests

These are **expected correct behavior** tests that fail against the baseline
production code. They are not assertions of faulty behavior. They are excluded
from the normal green discovery pattern (`*_spec.lua`) and must be explicitly
run before fixing each defect, then renamed to `*_spec.lua` and promoted into
normal CI. No broad refactor may begin with undisclosed regressions.

| Contract | Red reproduction | Status |
| --- | --- | --- |
| Selected build target list resolves its artifact | tests/known_failures/build_target_path_repro.lua | Real integration observed exception in CI on both versions, #418 run 48537901070; isolated Red pending |
| Restore resolved directory even without dirty base settings (#414) | tests/known_failures/session_restore_repro.lua | Known issue, Red pending |
| Respect build preset configuration for Ninja Multi-Config default configurations (#399) | tests/known_failures/multi_config_repro.lua | Known issue, Red pending |

Run each independently (nonzero expected before the fix, zero required after):
```sh
make deps/plenary.nvim
./scripts/test tests/known_failures/build_target_path_repro.lua
./scripts/test tests/known_failures/session_restore_repro.lua
./scripts/test tests/known_failures/multi_config_repro.lua
```

Additional source findings still need executable reproductions:
- QuickStart library templates refer to main.c/main.cpp or he.c, but QuickStart
  writes the selected project name as the library source file.
- Preset anyOf returns true after all conditions fail.
- Autocommand disabling after a previously enabled setup may retain an existing
  BufWritePre handler.
- Remaining known issues #412, #381, #330 need reproductions on supported hosts.

Never claim the separate Red tests are passing or use generic expected-failure
wrappers that could hide an unrelated crash. Record actual evidence in PRs.
