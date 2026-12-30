# Architecture

## Goals and compatibility contract

- Preserve documented setup options, public Lua API (`cmake.*`), command
  names/options, `Result` and callback contracts, target selection, session
  restoration, and optional backends (`quickfix`, `terminal`, `toggleterm`,
  `overseer`, `vimux`).
- Upgrade the minimum supported Neovim baseline to **0.10+** (`vim.uv`,
  `vim.system`, `vim.json`, `vim.islist`, native `nvim_open_win`) and eliminate
  all runtime and core test dependencies on archived `plenary.nvim`.
- Keep Lua and Neovim native mechanisms; no DI container, event bus, or
  unrequested runtime dependencies.

## Module layout and dependency rules

| Module | Responsibility |
| --- | --- |
| `plugin/cmake-tools.lua` | Lazy user-command registration; defers `require("cmake-tools")` until invocation |
| `lua/cmake-tools/init.lua` | Thin public Lua API facade delegating to `ProjectContext`, `Workflow`, `Pickers`, `SettingsUI`, and `Editor` |
| `lua/cmake-tools/project.lua` | Explicit `ProjectContext` (`editor_cwd`, `Config`, `revision`, `snapshot()`, `is_current()`) and save/switch lifecycle |
| `lua/cmake-tools/config.lua` | Project `Config` state, build-dir expansion, File API/TargetModel queries, and O(1) source-to-target index |
| `lua/cmake-tools/workflow.lua` | Configure, build, run, clean, install, test, and debug orchestration with explicit context and continuation guards |
| `lua/cmake-tools/pickers.lua` | Interactive `vim.ui.select`/`vim.ui.input` pickers, current-file commands, and target file picker orchestration |
| `lua/cmake-tools/settings_ui.lua` | Base/target settings popup editors and path variable substitution |
| `lua/cmake-tools/editor.lua` | Autocmd ownership (`cmaketools` augroup), compile database sync, native/legacy LSP refresh, virtual text hints |
| `lua/cmake-tools/process.lua` | Shared `ProcessSpec` dispatch, role ownership on singleton backends, once-only completion, progress spinner lifecycle |
| `lua/cmake-tools/job.lua` | Native `vim.system()` line-buffered async job runner |
| `lua/cmake-tools/shell.lua` | Shared shell detection and command construction for `terminal`, `toggleterm`, and `vimux` |
| `lua/cmake-tools/fs_path.lua` | Native build-directory Path with a [documented compatibility surface](upgrade.md) |
| `lua/cmake-tools/file_api.lua` | CMake File API v1/v2 query generation, `vim.uv.fs_scandir` index lookup, and reply validation |
| `lua/cmake-tools/target_model.lua` | Target listing, path resolution, and codemodel mapping |
| `lua/cmake-tools/session.lua` | Versioned (`version = 1`) atomic JSON persistence with trusted legacy Lua read-only migration |

### Dependency rules

- Public commands and Lua API call `workflow`, `pickers`, `settings_ui`, and
  `editor` with explicit context; none of these modules reverse-require
  `cmake-tools.init`.
- `project.lua` owns active `Config` and revision; `session.lua` persists only
  serializable settings/selections and refuses to overwrite unknown higher
  session versions.
- `process.lua` dispatches to backends and enforces single completion and
  singleton role ownership; optional backends (`toggleterm`, `overseer`, `dap`,
  `notify`, `telescope`) are loaded lazily on use.

## Calls across modules

The facade passes the current project, a typed `cmake.Api` reference and a function
that retrieves the active project to workflows and pickers. This is a shared
dependency. The modules can call a different command through the facade, for
example when launching a target requires a build. Tests intercept some of these
calls. Replacing public functions is not a supported extension mechanism.
Local helpers handle configure completion, target selection, launch, quick
commands and database publication. A project snapshot guards delayed results
even when setup replaces the context.

The internal Config method `get_code_model_info()` returns a target map and
an optional error Result. The public facade retains the v1 error return.
Source hints cache successful and failed reads until the project, build
configuration, reply directory or its revision changes. Explicit configure
success also refreshes this cache. CMake publishes a fresh index when it
regenerates. Editing a reply in place may require an explicit refresh.
