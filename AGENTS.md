# Agent development contract

This repository is a Neovim CMake integration, not an AI runtime. AI-native means
agents can independently discover contracts, make small changes, and validate
them with reproducible evidence.

## Read before editing
- Read README.md, docs/architecture.md, docs/development.md, and docs/regression-matrix.md.
- Read the relevant module and its tests; use docs/all_commands.md and
  docs/executor_and_runner.md for public behavior.
- Treat tests and the documented public API as contracts, not internal layout.
- Do not assume the README's minimum Neovim version is verified by CI.

## Required workflow
1. Identify user-visible behavior, compatibility requirements and affected tests.
2. Run the relevant existing tests and record the baseline.
3. For a fix or new feature, add a failing test and confirm it fails for the
   intended reason (Red). Implement the smallest change (Green). Refactor only
   with the suite green. For existing correct behavior, add characterization
   tests that pass against unmodified v1 before refactoring.
4. Run focused and full tests, formatting, and applicable integration checks.
5. Report actual commands, results, skipped checks and unresolved risks in the PR.

Do not disable, weaken, skip or rewrite assertions merely to obtain green CI.
Known bugs are not compatibility contracts: document them and land their
failing regression tests together with a fix. Never call a planned test passed.
Tests must be deterministic, assert observable behavior, isolate filesystem and
editor state, and avoid real user files, arbitrary sleeps and live services.
Use real CMake projects for end-to-end coverage and fakes only at external
boundaries. Test success, failure, cancellation and reentrancy where applicable.
Test names describe behavior, not milestone, PR or issue numbers.

## Safety gate
No broad production refactor until the regression matrix has executable evidence
for every supported feature, or an explicitly reviewed exception. Preserve
documented setup options, commands, Lua API, session compatibility and adapter
behavior. Breaking changes require a written migration plan and maintainer approval.
Do not merge or release without maintainer approval. CI green is necessary, not
sufficient; report gaps honestly. Do not change minimum supported Neovim version
or remove dependencies silently.

Keep this file concise. Put feature contracts near their tests or in module docs;
put evolution history in PRs. Update the regression matrix when coverage changes.
