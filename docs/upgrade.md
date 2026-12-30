# Upgrading to v2

Use Neovim 0.10 or later. Remove `plenary.nvim` from the plugin's dependency
list if nothing else needs it. Optional integrations such as Telescope can
still have their own dependencies. The regular tests run with Neovim alone
as the Lua host.

## Configuration and sessions

- Pass the complete configuration to each `setup()` call. Omitted options,
  including `cmake_kits_path`, revert to defaults. Saved project overrides
  still apply. The session key is the editor working directory and can
  restore a CMake project rooted in a subdirectory.
- Back up legacy Lua sessions before upgrading. The next successful save
  writes versioned JSON. See [migration and rollback](sessions.md).
  A saved string build target loads as a one-element list.
- A configure preset without `binaryDir` writes into the source directory.
  Set it explicitly for out-of-source builds. CMake makes the final decision
  on regex conditions outside the supported subset. Such presets may remain
  visible in the picker.
- Finish editing a settings window or answering QuickStart prompts before
  switching projects. QuickStart refuses existing destination files.

## Commands and shell quoting

Pass a list of raw arguments and a map of environment variables. Leave out
shell quotes around generator names, compiler paths and kit settings.
For example, use `"generator": "Ninja"` in [CMakeKits.json](cmake_kits.md).

The native POSIX terminal in its default mode passes arguments and environment
values literally. A value like `/opt/x:$PATH` retains the dollar sign. Expand
variables in Lua before dispatch when that is what you intend.

```lua
local config = require("cmake-tools").get_config()
config.base_settings.env.PATH = "/opt/x:" .. vim.env.PATH
config.target_settings.app = { args = { vim.env.HOME .. "/input file" } }
```

A trusted environment setup script still runs as shell code. Use
`:CMakeStopRunner` or `:CMakeStopExecutor` to discard an unsubmitted editable
command. The terminal backend can also detect an interrupted command after
observing its child process. An interruption before that observation may
require the stop command.

## Lua integrations

`get_build_directory()` returns a native Path. The v1-compatible surface
includes `filename`, `sep`, string conversion, concatenation, `/`, `joinpath`,
`parent`, `parents`, `absolute`, `is_absolute`, `exists`, `is_file`, `is_dir`,
`mkdir`, `touch`, `read`, `readlines`, `write`, `rm`, `expand`, `make_relative`
and `normalize`. The latter two update `filename`. Paths outside the base
remain absolute with `make_relative`, and `normalize` abbreviates the home
directory. Use a copy for display to avoid changing the active path.

```lua
local dir = require("cmake-tools").get_build_directory()
local display = dir:joinpath():normalize(vim.uv.cwd())
```

This is a filesystem subset. Use `vim.uv` for asynchronous I/O, `vim.uri_to_fname`
for URIs and `vim.fn.fnamemodify` for other display transformations.
If your code depends on Plenary-specific methods or metatable identity,
construct your own Plenary Path from `dir.filename` and declare that dependency
in your own configuration.

The public `get_model_info()` still returns a target map on success and a
failure Result on error. Internal `Config:get_code_model_info()` returns a
map first and an optional error second. Use `result:is_ok()` for command
callbacks. Debug success means the launch was submitted to nvim-dap.
Empty test discovery, cancellation, hidden presets and missing models after
automatic configuration complete with an error Result.
