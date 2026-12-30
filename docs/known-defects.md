# Baseline defects and fix status

All historical v1 baseline reproductions were promoted to required passing
regression suites and verified on v2:

- Historical Red baseline evidence is preserved in
  [CI run 48542590937](https://github.com/Civitasv/cmake-tools.nvim/actions/runs/48542590937).
- All 19 baseline reproductions plus subsequent v2 boundary, session, path,
  terminal, and zero-dependency regressions run as ordinary required tests in
  `tests/*_spec.lua` and `tests/integration/*`.
- Minimum supported Neovim was upgraded from 0.7 to 0.10+, and all runtime
  and core test dependencies on archived `plenary.nvim` were removed.
- Historical session files remain readable via the legacy `.lua` fallback;
  new saves write versioned atomic JSON (`version = 1`) using hashed project
  keys.
