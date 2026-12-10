# v2 architecture specification

Status: staged implementation in PR #418; draft until all required evidence is
reviewed. Baseline: v1 9b6b06f8; regression/fix HEAD 527cc21f. This document is
a plan, not a claim of completed work. Keep it short and move durable behavior
contracts into module documentation and tests when implemented.

## Goals and non-goals

- Preserve README setup options, public Lua API, command names/options, return
  and callback behavior, target selection, session restoration and optional backends.
- Keep Lua and Neovim native mechanisms; no new runtime dependency, DI container,
  event bus, scheduler framework, or rewrite. Keep single active task policy
  unless a separate feature contract is approved.
- Separate project state, CMake model, workflow, process and editor integration.
  Explicit dependencies and small behavior-oriented tests are more important
  than file count or arbitrary LOC targets.
- Minimum Neovim support is upgraded in v2 to **0.10+** (`vim.uv`, `vim.system`,
  `vim.json`, `vim.islist`, native `nvim_open_win`), eliminating all runtime
  and core test dependencies on archived `plenary.nvim`.
  No changes to supported backends by silent fallback.

## Contracts and implementation sequence

| Stage | Scope and implementation | Executable acceptance / stop condition |
| --- | --- | --- |
| 01 Baseline | Complete existing regression matrix; fix Windows terminal and CI environment; pin test dependencies; bound suites; aggregate all lanes | Existing 37 regular suites plus native Windows, real optional plugins, GDB, ARM, LSP, minimum-version probes, format; all required checks green; document actual gaps |
| 02 Project context | Introduce explicit source root, editor cwd, settings, mutable selections, build directory and revision; snapshot inputs at task start; centralized project change and save/restore | A→B and A→B→A; source/build directory changes within same object; selection cancellation; old callbacks never publish into new context; old completion exactly once; no accidental second task |
| 03 Process lifecycle | Single internal ProcessSpec (cmd, argv, cwd, env, env_script, role); one coordinator for run/execute; normalize completion and error; keep existing adapter interface through compatibility wrappers | Success/nonzero/spawn failure/cancel/duplicate and late completion; same backend for both roles; real process argv/env/cwd; no false success from unsupported completion; user-visible result compatibility |
| 04 CMake model | Separate File API query/read/validation, selected configuration and targets from project settings; coherent snapshot keyed by reply/build root/config; invalidate after external regeneration and selection changes | Real single/multi-config CMake; stale/missing/malformed index, target reply, artifacts and sources; absolute/relative paths; target and source mapping; no unhandled parse exceptions; cache invalidation |
| 05 Workflow | Extract configure/build/run/clean/install/test/debug orchestration into focused functions using explicit context; init.lua remains API facade; keep opts and callbacks | Existing public API and end-to-end suites; unconfigured configure→build→run; bang; preset selection and cancel; failure stops chain; exactly once completion; current-file ambiguity |
| 06 Editor integrations | Extract autocmd ownership, DAP, LSP, Telescope, settings UI as needed; register/unregister idempotently; guard optional dependencies | Lazy loading and repeated setup; project switch; real optional plugins; GDB breakpoint; native/legacy LSP restart; picker selection/cancellation; no obsolete watchers |
| 07 Session | Versioned data-only format, validate keys/types, atomic replacement; migrate trusted legacy session without silently losing settings; retain legacy read compatibility until reviewed | Round trip, corruption, schema/version, collision, list override, failed write, legacy migration, Windows paths; no execution of new session files |
| 08 Shell/fs/environment | Centralize platform path and argv semantics; avoid string concatenation except at actual shell boundaries; retain env setup scripts and aliases with capability limits | Spaces, Unicode, quotes, empty args, shell metacharacters, cwd, env and exit codes on supported shells; symlink and copy; no regression in documented options |
| 09 Performance | Measure startup, repeated target queries and large projects; lazy-load only needed plugins where compatible | Reproducible benchmark with baseline, no stale data, no regressions in real workflow; do not invent performance targets without measurements |
| 10 Release | Review public API and configuration compatibility, regression matrix, support matrix, migration instructions and remaining defects | Latest HEAD ci-required success, actual supported version evidence, reviewed exceptions and maintainer approval; no merge or release otherwise |

## Dependency rules

- Public commands and Lua API call workflows and editor entry points.
- Workflow takes project context explicitly and consumes CMake model/process
  APIs. Model and process do not depend on public init.lua.
- Project owns current state and context revision; sessions persist only
  serializable user selections/settings, never process handles or caches.
- Process dispatches to backends. Backend capability and completion must be
  honest: Vimux currently reports submission as success, not process success.
  Preserve documented legacy behavior at the public boundary while defining
  a truthful internal submission/completion distinction; any breaking behavior
  change needs explicit approval. Do not require every backend to support
  every capability.
- Integrations depend on public/context/model APIs rather than private mutable
  globals; no circular dependencies introduced.
- Prefer extraction into existing modules before adding new files. No module
  solely to forward one call except public compatibility facades.

## TDD and delivery gates

For a bug, first record a meaningful Red against unchanged production behavior.
For a refactor, first record green characterization evidence, then extract
without modifying assertions. Keep tests named by behavior, not phase/PR number.
Focused tests precede full checks; preserve real integration assertions.
Each stage must state commands run, commit/run IDs, skipped checks, limitations,
and compatibility impacts. Do not represent a submitted fix as verified.
Broad production refactoring remains blocked while the baseline is red or
remaining matrix obligations lack executable evidence or reviewed exceptions.
Each stage should be a reviewable commit or batch on v2. Do not force-push,
merge, publish, raise minimum Neovim version, or alter branch protection
without explicit maintainer approval.

## Initial evidence

At 527cc21f, run 48547043976 finished 13/15 successful, with APT failure on Linux
stable and native Windows cmd terminal completion failure. The latter is an
existing Red and must pass with unchanged assertions. The first follow-up
attempt sends CR (terminal Enter) instead of CRLF on Windows; it is a hypothesis,
not a confirmed root cause. No local Neovim or Windows execution is available
in this editing environment; GitHub CI must verify it. The refactor gate stays
closed. Remaining gaps are enumerated in regression-matrix.md.

Follow-up evidence: run 48552119030 showed the first CR-only attempt did not
resolve the Windows cmd completion Red; the original input behavior is restored.
The run also exposed an empty Plenary revision in the Makefile command. Use
make-native shell expansion, check the pinned value, and skip fetch only when
the checked-out commit matches. A local make -n probe confirmed the exact
revision is passed and an already matching checkout is not fetched. The test
runner captures output to a file rather than a pipe so inherited descriptors
cannot block tee after the editor exits. Full CI still required.

## Scoped refactor start

Maintainer requested starting the refactor on the existing PR. Run 48552539114
at 3f13a1fa completed with 14/15 validation lanes green; only the native Windows
cmd terminal completion contract failed, and ci-required correctly failed.
Proceed with a narrowly scoped behavior-preserving extraction of project
session ownership and shared runner/executor dispatch. This is not permission
to waive Windows or other remaining coverage. The existing terminal adapter
is untouched, and every validation lane remains mandatory.

The initial extraction retains the public Config object and its mutable
source-root selection, existing job policy, existing callbacks, errors and
adapter behavior. It does not yet implement project revision snapshots,
cross-project continuation guards, cancellation normalization, backend role
isolation or truthful Vimux completion. Those need specific Red evidence
before changing behavior. Full CI on the new commit is required.

## Project and process contract fixes

Red commit 8752f0dd, run 48557947973 (Linux 0.11.5 job 149192168522):
four added assertions failed for the intended reasons: duplicate completion
(two callbacks), nil exit code (Lua concatenation exception), source-root
mutation (wrong compile database published), and obsolete auto-configure
continuation (no result). The Green attempt uses a project identity/revision
snapshot and completion guard. Configure snapshots include the resolved build
directory; recursive workflow continuations allow legitimate configure
directory resolution but reject explicit source/build directory changes.
Public Result codes remain unchanged; an obsolete continuation reports
CMAKE_RUN_FAILED. Existing standalone configure completion still returns its
actual process result without publishing stale data. Duplicate exit/output
events are ignored; missing exit code is failure, not success. This is not
yet a complete cancellation or backend-isolation implementation.

## Debug / CTest continuation and startup failure

At 4ca4dd0c run 48558371777 the four earlier Red contracts passed on Linux
0.11.5, stable and nightly. The Windows terminal remains the known failing
contract (now shard 2 because the suite inventory changed). macOS was cancelled
by a newer commit. New tests at eca2ac09 reproduced startup exceptions and two
CTest continuation bugs; the debug fixture was corrected in b7355b10 to
exercise an actually unconfigured project, with format fixed. Run 48559339399
confirmed the corrected debug failure (missing callback) on Linux stable,
job 149197195229. The fix guards CTest discovery and delayed selection and
debug continuations, forwards failure results instead of retrying failed
configure, and converts synchronous backend startup exceptions to a single
failed completion. Successful DAP/CTest submission behavior is unchanged.
Role isolation, asynchronous spawn failures, and cancellation remain open.

## Shared adapter ownership and remaining quick workflow guards

At 077d99d5 run 48559627727 completed with 14/15 validation jobs successful;
the only failure was the existing native Windows terminal contract. All
four Debug/CTest/startup regressions passed on Linux 0.11.5 (job 149198189527).
Red 65c5adfa, run 48562314638, nightly job 149207693308, reproduced overlapping
dispatch replacing its owner, stopping the other role, Overseer task creation
failure with no completion, and delayed quick-build selection across a switch.
The fix serializes plugin-dispatched work per singleton adapter and releases
ownership before invoking completion. Stop targets the original owner options
and ignores the other role while a task is pending. Different backends retain
the current executor policy; no claim of independent concurrent instances.
Vimux submission cannot observe completion; its legacy semantics remain.
Quick-build/run continuations and delayed selections use the project guard.
Overseer task creation failure now reports nonzero completion. Full CI pending;
asynchronous adapter-specific failures, cancellation guarantees and remaining
picker paths still need evidence.

## File API and target model boundary

At d5e42daf, run 48562635073 confirmed the four shared-adapter and quick
workflow contracts on Linux 0.11.5, stable and nightly, plus macOS. The
three failing jobs were formatting, ARM package installation, and the
known Windows terminal regression. f5b97a9d corrected formatting and
reuses installed cross-toolchain prerequisites without dropping the real
ARM test. It also introduced four File API regressions. Run 48572536019,
stable job 149244180526, confirmed all four failed for their intended
reasons: missing target file, malformed target type, malformed latest index,
and utility target without sources. Format passed on that Red commit.

Extract the query/JSON/index boundary to file_api.lua and list/map
construction to target_model.lua. Preserve Config methods and Result
codes, configuration selection and latest-index authority. Missing or
malformed target replies produce a failed Result rather than throwing;
the low-level target reader returns nil. Utility sources are optional.
No caching or broad public API changes in this pass; additional target
path and editor consumer contracts remain open. Full CI required.

## File API regression recovery and target path/cache boundaries

The first extraction 340f26a1 introduced a local variable named type that
shadowed Lua's built-in type() and broke target list validation, including
real Configure workflows, DAP, and optional plugins (run 48572819892).
The isolated fix 3550403f renamed the local to target_type; run
48574480962 passed all three Linux editor lanes, GDB, optional plugins,
ARM cross-toolchain and all four earlier File API regression contracts.
StyLua requested formatting of the longer source record; the follow-up
uses the exact table.insert layout requested by its diff.

Red 476ff092, run 48574787239, Linux stable job 149252579289 confirmed four
additional failures: duplicate root prefix on absolute target paths,
stale source mapping after build-directory or build-type changes, and a
missing target reply raising in the file picker. The scoped fix shares
path resolution across target listing and selected artifact lookup,
keys the existing virtual-target cache by source root, reply directory
and build type, retries failed cache entries, and returns an empty
picker file list on missing target reply. No new cache framework.
External regeneration detection without plugin Configure, generated-source
semantics and other editor consumers still need independent contracts.
Full CI pending; Windows terminal still required.

## Workflow extraction: clean, install and CTest

At 93247a2d run 48575149820, Linux 0.11.5 job 149253627893
confirmed the four path/cache/picker contracts green. Linux stable and
nightly, macOS, format, optional plugins and ARM also passed. Windows
native terminal still failed; GDB was cancelled during APT setup, not
a failed debugger assertion. Reuse installed GDB/toolchain where present;
the actual breakpoint test remains mandatory.

The next scoped behavior-preserving extraction moves Clean, Install and
CTest orchestration to workflow.lua, including common active-job,
configuration and continuation guards. The facade supplies the current
ProjectContext and the public configure operation to CTest, plus a guard
which checks the current context rather than a captured obsolete context.
No new workflow object or DI framework. Public functions and the CTest
adapter protocol are unchanged. Existing clean_unconfigured_spec,
ctest_contract_spec, ctest_multiple_args_spec, workflow_continuation_spec,
cmake_workflow_spec, preset_workflow_spec and public_api_spec serve as
characterization tests; no assertion changes. This is a scoped extraction,
not completion of V2-05 or a waiver of the Windows gate. Full CI required.

## Core workflow extraction

The scoped Clean/Install/CTest extraction at 0f22ea91 passed 14 of 15
validation jobs in 48577069236, including real GDB and ARM. Only the
native Windows terminal contract failed. Extend the same extraction to
Configure, Build, Run, QuickBuild/QuickRun, Debug/QuickDebug. Keep the
public facade as an explicit collaborator for selection, editor hooks,
and public recursive dispatch, including test doubles; no reverse require
of init.lua. Every workflow captures its starting context and checks
against the facade's current context before continuing. Do not change
command arguments, callbacks or assertions in this extraction. Remaining
picker/current-file behavior and cancellation contracts still need work;
Windows remains required.

## Editor and session boundaries

Core workflow extraction 9f447989 passed all three Linux lanes, GDB,
ARM, and optional plugins in 48578365457; formatting corrected in
0f05ba4b. Editor duplicate CursorMoved registration was reproduced
(3 instead of 1) in 48578563114, job 149265804994. Corrected session
fixture 5c4e0107 / 48578835452, stable job 149266686943, confirmed
three failures: absent versioned JSON, valid payload ignored, and
destructive serialization failure. Unknown version rejection was
already green on the old reader (which ignored all JSON).

Move compilation database and autocmd ownership to editor.lua; clear
the owned augroup on repeated setup, guard delayed regenerate/scratch
callbacks, and preserve user enter events. Session writes versioned
JSON to a temporary sibling and renames it over the destination only
after successful serialization and write. Read JSON with top-level
and base-setting type checks; retain trusted legacy Lua read with an
empty environment for migration and keep legacy files untouched.
This is not a parser for untrusted legacy Lua; do not import arbitrary
legacy files. Deeper schema validation, failed rename and migration
write-back tests remain open. No new runtime dependencies. Full CI required.

## Terminal shell and lifecycle fixes

At b0a41b97, Linux stable, nightly, 0.11.5, GDB, ARM and format passed
in 48579229014; the new editor and all four session assertions passed
in nightly job 149268287111. Native terminal new Reds at babcebee /
48579489601, Linux 0.11.5 job 149269139797, confirmed shell metacharacter
and space-containing environment value corruption and no completion
after terminal destruction. Fix non-alias POSIX shell argument quoting,
quote completion file paths, namespace completion files per editor
process, and detect terminal disappearance in the existing polling loop.
Use a bounded initial prompt wait for freshly created Windows CMD
terminals as a hypothesis for the historical ConPTY failure; the old
Windows real integration assertion remains unchanged. CMD environment
assignment separation corrected; PowerShell and shell-alias edge cases
remain open. This is not a verified Windows fix until its lane passes.

## Performance boundary

At 4851f7bc, the two new native POSIX terminal contracts passed in
48579852428 nightly job 149270580587. Windows shard 3 (149270580981)
reported "Can't send data to closed stream" after prompt readiness,
so readiness alone is not a fix.

Red c2e99204 / 48580176248 Linux 0.11.5 job 149271764492 confirmed
stale source maps after an external index publication and three eager
optional plugin imports. Keep the existing source cache, add a cheap
reply-directory mtime/ctime signature, and lazy-load Overseer/Toggleterm
at use/availability checks (including plugins loaded after initial import).
This relies on CMake publishing new filenames and filesystem timestamp
precision; manually editing a reply in place is not covered. Add a real
200-target CMake model benchmark recording cold/warm query time and
asserting no additional target reads across 100 warm queries. Timing
is evidence, not a machine-dependent threshold. Benchmark CI pending.

## Windows closed-stream recovery attempt

Preserve the existing interactive CMD path; only if send raises the
specific closed-stream error from 48579852428, start the command through
a replacement terminal using a temporary CMD script as its startup
argument. Do not replay accepted input or change manual-send mode.
The original Windows test remains unchanged. This is an attempted fix,
not verified until the native Windows lane passes.

## Unified acceptance review

The Windows closed-stream recovery at 7d1e8993 passed the original unchanged
Windows native terminal test in run 48580892270, job 149274305806. Linux
0.11.5 passed 132 regular assertions across 39 suites; the 200-target real
benchmark recorded 9.406 ms cold, 1.856 ms for 100 warm queries, 200 target
reads total (stable job 149274306034). See [acceptance review](v2-acceptance.md)
for the current status, remaining obligations and reproduction commands,
and [session migration](sessions.md) for the new persistence format.
