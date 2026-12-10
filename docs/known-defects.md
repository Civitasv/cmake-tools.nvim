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

## Additional independently reproduced baseline defects

At `07aa5922` ([CI run 48541912242](https://github.com/Civitasv/cmake-tools.nvim/actions/runs/48541912242)), the Red lane confirmed the original six and eleven new reproductions:

| Defect | Reproduction |
| --- | --- |
| Session paths collide | session_collision_repro.lua |
| Corrupt session prevents initialization | session_corruption_repro.lua |
| Malformed File API throws | file_api_corruption_repro.lua |
| Old compile database link is not replaced | symlink_replace_repro.lua |
| Async configure completion crosses project boundary | async_project_switch_repro.lua |
| Disabling regeneration leaves a handler | disable_regenerate_repro.lua |
| LSP requires removed APIs/legacy command | lsp_native_repro.lua |
| Stale File API model selected instead of indexed reply | stale_file_api_repro.lua |
| False regex condition not filtered | preset_regex_repro.lua |
| No-op clean does not complete its callback | clean_unconfigured_repro.lua |
| C++ library QuickStart fails configure | quickstart_cpp_library_repro.lua |

The minimum-version probe additionally found a real `vim.fs` compatibility defect
on Neovim 0.7.2 (copy database); `minimum_version_copy_repro.lua` verifies the
specific failure separately. The supported-version declaration is unchanged.

The CTest multi-argument boundary Red (`ctest_multiple_args_repro.lua`) was
confirmed in run 48542590937. That run plus the separately verified 0.7.2 Red
brings the specific Red inventory to 19 unique contracts.

## Windows full-suite findings (not waived)

- Current-file dispatch fails for mixed Windows path separators (real workflow
  assertion fails: expected target `app`, got nil).
- Regenerate-on-save fails to create an autocmd (`E65: Illegal back reference`)
  for Windows paths; configure completion may be lost and the test times out.
- Native cmd.exe terminal initially failed creating its temporary state
  directory via Plenary. The fixture now creates the editor data root; rerun
  required to establish whether remaining failures belong to production.

The first two have focused `tests/integration/windows_path_repros.lua` tests.
Full Windows shards stay mandatory and red if any behavior fails. No assertion
is removed to obtain a green status. See runs 48542145384 and 48542590937.
