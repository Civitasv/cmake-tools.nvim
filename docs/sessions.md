# Session

Each project has a session that records selections and settings changed from
setup defaults. On every platform, the data directory is:

```lua
local session_dir = vim.fn.stdpath("data") .. "/cmake_tools_nvim/"
```

Run `:echo stdpath("data")` to see its location. The filename is the SHA-256
of the editor working directory (normalized and case-folded on Windows),
followed by `.json`. The explicit CMake source root is stored separately.

## JSON format

The session is data-only JSON, with a versioned envelope:

```json
{
  "version": 1,
  "config": {
    "build_type": "Debug",
    "build_target": ["app"],
    "launch_target": "app",
    "base_settings": {
      "build_options": ["-j4"],
      "working_dir": "${dir.binary}"
    },
    "target_settings": {
      "app": { "args": ["two words"] }
    }
  }
}
```

New writes are serialized before writing a temporary sibling file and
atomically replacing the existing session. A serialization or write/rename
failure is logged and does not truncate the previous session. Only persisted
settings/selections are loaded, not arbitrary runtime fields. Unknown versions
or malformed JSON are ignored with a warning rather than interpreted as Lua.

## Migration and rollback

When no JSON session exists, cmake-tools reads the historical hashed Lua file
or the earlier separator-stripped filename. Old cache directories are still
migrated to the standard data directory. The next successful save writes
JSON; the existing legacy Lua file is left in place. The old Lua reader is
restricted to an empty global environment but still executes a Lua chunk:
only trusted locally generated legacy sessions should be present. Do not
import untrusted Lua session files.

To return to v1, keep a backup of the legacy session files. v1 does not read
v2 JSON, so changes made only in v2 will not automatically migrate backward.
Do not delete the JSON files unless you intend to reset the corresponding
v2 sessions. The settings and target-settings editor continues to use its
existing Lua-based UI; it is distinct from on-disk session serialization.
