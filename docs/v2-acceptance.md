# v2 acceptance review

This is a review checklist, not an approval to merge or a claim that all
supported behavior is fully covered. Review PR #418 and the executable
regression matrix before changing release status.

## Current implementation

| Stage | Implementation status | Remaining acceptance |
| --- | --- | --- |
| 01 CI/baseline | Zero-dependency built-in runner (`tests/runner.lua`), isolated suites, timeout, aggregate gate, Neovim 0.10.4 minimum probe | Latest HEAD all validation jobs and aggregate green |
| 02 ProjectContext | Explicit project identity/revision and guarded core async continuations | Additional A-to-B-to-A/current-file/picker coverage |
| 03 Process | Shared dispatch, once-only completion, role ownership, startup error/terminal destruction handling | Adapter-specific async cancellation and truthful internal Vimux submission distinction |
| 04 File API | Reader/target model extraction, target/index validation, absolute paths and cache invalidation | More malformed shapes, generated-source and external-regeneration platform edge cases |
| 05 Workflow | Configure, Build, Run, Debug, Quick variants, Clean, Install, CTest extracted | Remaining current-file/picker and discovery failure contracts |
| 06 Editor | Autocmd ownership, stale save/scratch guards, compile database/LSP extraction | Telescope/current-file edge cases, lazy manager and real repeated registration permutations |
| 07 Session | Versioned JSON, atomic replacement, legacy compatibility, initial field validation | Failed rename, deep schema validation, migration round-trip and unknown-version write policy |
| 08 Shell/FS/env | Literal POSIX argv, per-process terminal completion files, closed terminal handling, CMD fallback | PowerShell and shell-alias parity, full Windows/Unicode/quote/env matrix |
| 09 Performance | Lazy command registration (`plugin/cmake-tools.lua`), optional adapter lazy imports; O(1) source hint index, cache revision and real model benchmark | Broader cold startup and cross-machine/project measurements |
| 10 Release review | This checklist and migration docs | Maintainer review, latest full CI, outstanding contracts or explicitly reviewed exceptions |

## Verified evidence

Code commit `7d1e8993`, [run 48580892270](https://github.com/Civitasv/cmake-tools.nvim/actions/runs/48580892270):
Linux 0.11.5 passed **132 tests in 39 regular suites** (job 149274305926);
Linux stable/nightly, format, all four Windows shards, real GDB, both
LSP lanes, optional real plugins, and Neovim 0.7 initialization/copy
were observed successful. Native Windows CMD terminal (job 149274305806)
passed its original unchanged real command test with spaced cwd and
zero/nonzero exit codes. At the time this review was authored, ARM and
macOS had not completed. Latest HEAD still requires its own aggregate check.

The real 200-target CMake benchmark in Linux stable job 149274306034:
cold mapping 9.406 ms; 100 warm queries 1.856 ms total; 200 target
JSON reads in total. No extra target reads on warm queries. This is one
runner measurement, not a cross-version performance comparison.

## Reproduce

```sh
git checkout v2
make test
./scripts/test tests/integration/model_benchmark.lua
```

For real optional plugins and GDB (with platform prerequisites installed):

```sh
./scripts/test-plugin-deps
./scripts/test tests/integration/optional_plugins.lua
./scripts/test tests/integration/gdb_debug.lua
```

Windows PowerShell with CMake, Ninja, Neovim and pinned Plenary available:

```powershell
./scripts/test-windows.ps1 -Files @("tests/integration/windows_terminal.lua", "tests/integration/windows_workflow.lua", "tests/integration/windows_path_repros.lua")
```

Use the workflow's remaining jobs for ARM, native/legacy LSP, minimum
version and complete Windows coverage. The minimum-version probe covers
initialization and database copy on Neovim 0.10.4.

## Maintainer smoke review

- [ ] Configure, build, run, debug and CTest using a real project with
  kits/variants and a project with configure/build/test presets.
- [ ] Switch projects while a task or picker is outstanding; old tasks must
  not publish into the new project.
- [ ] Use quickfix and terminal as separate roles, then the same backend;
  stop only the role owning the active task.
- [ ] Verify repeated setup, compile database, LSP refresh, source hints and
  target picker behavior.
- [ ] Reopen a project with legacy sessions, change settings and verify JSON
  round-trip; review [migration and rollback](sessions.md).
- [ ] Confirm real Windows terminal input/output and repeated run, including
  manual-send mode if used. Review PowerShell/alias gaps separately.
- [ ] Check latest `ci-required`, review the regression matrix, explicitly
  resolve or approve remaining exceptions before release.

No merge, tag, release, minimum-version change, or branch-protection change
is authorized by this review.
