# v2 acceptance review

## Current implementation status

| Area | Status | Notes |
| --- | --- | --- |
| 01 CI & zero-dependency baseline | Implemented | Zero-dependency built-in runner (`tests/runner.lua`), isolated suites, 90s timeout, StyLua gate, Neovim 0.10.4 minimum probe |
| 02 ProjectContext | Implemented | Explicit project identity/revision (`project.lua`), `snapshot()`/`is_current()` guards across workflows, pickers, and current-file commands |
| 03 Process & Job | Implemented | Shared `process.lua` dispatch, once-only completion, role ownership, native `vim.system()` `job.lua`, timer cleanup in `notification.lua` |
| 04 File API & Path | Implemented | `file_api.lua` (`vim.uv.fs_scandir`), `target_model.lua`, `fs_path.lua` zero-dependency `Path` preserving `get_build_directory()` compatibility |
| 05 Workflow & Facade | Implemented | `workflow.lua`, `pickers.lua`, `settings_ui.lua` extracted; `init.lua` acts as thin public API facade preserving all `master` symbols |
| 06 Editor integrations | Implemented | Idempotent `cmaketools` augroup, O(1) source-target index, lazy `notify`/`dap`/`overseer`/`toggleterm`, native/legacy LSP refresh |
| 07 Session persistence | Implemented | Versioned JSON (`version = 1`), atomic sibling temp+rename, legacy Lua migration, refuses to overwrite unknown higher versions |
| 08 Shell & Terminal | Implemented | Shared `shell.lua` helpers, literal POSIX argv quoting, per-PID completion files, Windows CMD closed-stream recovery, safe terminal buffer teardown |
| 09 Performance | Implemented | Lazy command wrappers in `plugin/cmake-tools.lua`, lazy optional plugins, reply mtime/ctime cache invalidation, real 200-target benchmark |
| 10 Compatibility & Docs | Implemented | Public Lua API, user commands, setup options, and `Config` methods verified against `master`; see [session migration](sessions.md) |

## Verified evidence

- **Local suite (macOS arm64, Neovim 0.11.6, zero `plenary.nvim`)**:
  42/42 suites (39 regular `*_spec.lua` suites + `model_benchmark.lua` +
  `minimum_version.lua` + `minimum_version_copy.lua`), 153 tests passing,
  0 failures, 0 errors; `native_terminal_spec.lua` verified 5 consecutive runs.
- **GitHub CI (`0881e1f`, [run 48598560048](https://github.com/Civitasv/cmake-tools.nvim/actions/runs/48598560048))**:
  14/14 completed validation jobs green (`Format`, Linux `v0.11.5` / `stable` /
  `nightly`, Neovim `v0.10.4` minimum probe, all 4 Windows shards, optional real
  plugins, real GDB breakpoint, real ARM cross-toolchain, legacy & native LSP
  refresh); `macos-latest` awaited runner allocation.

## Upgrade notes (v1 to v2)

- Minimum Neovim version is now **0.10+**.
- `plenary.nvim` is no longer required at runtime or for core unit/integration
  tests (`plenary.nvim` is only fetched as a transitive dependency of
  `telescope.nvim` in `scripts/test-plugin-deps`).
- Existing v1 Lua sessions are automatically read on first load and saved as
  versioned JSON on exit without deleting the legacy `.lua` files; see
  [session migration](sessions.md).

## Reproduce locally

```sh
make test
./scripts/test tests/integration/model_benchmark.lua
```

With optional real plugins (`toggleterm`, `overseer`, `vimux`, `telescope`, `nvim-dap`, `nvim-notify`) and `tmux`/Python 3 installed:

```sh
./scripts/test-plugin-deps
./scripts/test tests/integration/optional_plugins.lua
```

Windows PowerShell with CMake, Ninja, MSVC, and Neovim:

```powershell
./scripts/test-windows.ps1 -Files @("tests/integration/windows_terminal.lua", "tests/integration/windows_workflow.lua", "tests/integration/windows_path_repros.lua")
```
