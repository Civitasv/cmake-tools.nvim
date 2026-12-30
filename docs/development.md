# AI-native development and TDD

## Objective

Make the plugin safe to evolve, without adding AI features to the plugin.
See [architecture](architecture.md) for the module layout and dependency rules.
Production refactoring is gated by verified regression evidence.

## Evidence loop

Discover → specify → reproduce → Red → Green → Refactor → verify → review.
For characterization, observe existing behavior and write a passing test first;
do not manufacture a Red result. For a bug, demonstrate a meaningful Red result
before fixing. Separate evidence from hypotheses. A test must fail if the
contract it protects is violated.

Use four layers:
- Unit: pure calculations and parsing (presets, variants, kits, environment).
- Contract: command options, callbacks, adapter lifecycle, public API and errors.
- Integration: headless Neovim with real CMake, Ninja, compiler, CTest and temp projects.
- Compatibility: platform and Neovim version matrix; actual optional plugins and
  interactive behavior when a headless fake is insufficient.

## Commands

Install Neovim, CMake, Ninja, a C/C++ compiler and GNU coreutils (timeout or gtimeout). From the repository root:
```sh
make test
./scripts/test tests/core_contract_spec.lua
./scripts/test tests/cmake_workflow_spec.lua
stylua --check -f ./stylua.toml .
```

The test launcher runs each suite in its own disposable HOME and XDG directories
and bounds each suite to 90 seconds, with a 5-second forced termination grace period.
It fails for nonzero Neovim exit status or missing/failing runner summaries from
`tests/runner.lua`. Tests must not silently skip a missing tool.
CI runs the complete regular suite on Linux (0.11.5, stable and nightly) and macOS
(stable), plus sharded Windows regression tests, pinned real optional integrations,
real GDB, ARM, legacy/native LSP, and documented minimum Neovim 0.10.4 probes.
The ci-required job requires every lane to succeed. Complete the remaining platform obligations before release. See [regression matrix](regression-matrix.md) for unresolved coverage.

## Definition of done

Every PR names its behavior contract and links executable evidence, lists
compatibility impact and discloses checks not run. Before refactoring, run
the same tests on the original behavior and the changed behavior; do not
replace integration assertions with mocks. New defects get regression tests.
Keep test fixtures small, isolate temp directories, and avoid machine-dependent
paths. A passing suite does not certify features absent from the matrix.

## Optional plugin integration

Run `./scripts/test-plugin-deps` and `./scripts/test tests/integration/optional_plugins.lua`
with tmux and Python 3 installed. The separate CI lane loads pinned real plugins.
The DAP peer is a deterministic protocol fixture, not an actual debugger.

On Windows, run `./scripts/test-windows.ps1 tests/integration/windows_workflow.lua`
from a developer PowerShell with the MSVC toolchain and Ninja. This command runs the focused Windows workflow; CI also runs the native regression shards.

The native Windows job discovers every regular suite except the POSIX shell
terminal suite, which requires its own native Windows backend equivalent.
Path assertions compare normalized paths; this does not relax artifact or
content assertions. LSP legacy integration runs on 0.11.5; native refresh
without the legacy command is independently reproduced on stable.

Windows normal tests are sharded by sorted file paths and each suite has a
90-second bounded process timeout and a separate output drain deadline. The
POSIX native terminal suite is replaced on Windows by a native cmd.exe suite.
Nightly runs the complete POSIX suite. The documented minimum 0.10.4 runs
initialization and database-copy tests. Real GDB breakpoint/continue and real
LSP client integration have their own jobs.

## Test runner choice

Keep the built-in runner for regular development and CI. Busted with nlua
offers test-name filters, spies and richer diffs. Adopting it would add a
Lua toolchain and a second set of dependencies to bootstrap on every platform.
Before switching, verify the existing per-suite Neovim process, isolated
directories, timeout, failure reporting and Windows shards on each platform.
The current runner keeps these checks reproducible without installing Lua
packages. The optional Telescope fixture loads its own pinned Plenary copy.

For an unusually long macOS temporary directory, run the optional plugin
suite with `TMPDIR=/tmp` so that the tmux socket fits the OS path limit.
