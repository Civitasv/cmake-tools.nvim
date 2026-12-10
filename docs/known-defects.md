# Baseline defects and fix status

The original Red evidence is preserved in [CI run 48542590937](https://github.com/Civitasv/cmake-tools.nvim/actions/runs/48542590937), and the Neovim 0.7-specific evidence in [run 48543067446](https://github.com/Civitasv/cmake-tools.nvim/actions/runs/48543067446). All 19 reproductions were moved to ordinary required passing suites (native LSP and minimum-version copy run in their dedicated integration lanes). No expected-failure bypass remains. Fixes are submitted; current CI verification is pending.

Windows path and terminal reproductions remain mandatory. See the regression matrix for remaining coverage gaps. Historical session files remain readable via the legacy filename fallback; new saves use hashed project keys.
