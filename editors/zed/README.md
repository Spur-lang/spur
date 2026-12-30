# SPUR for Zed

First-party Zed editor extension for the **SPUR** programming language, wired directly to `spur lsp`.

## Features

- Launches `spur lsp` (falling back to `spur3 lsp` if `spur` is not on `PATH`)
- Language configuration (`-- ` line comments, `.spur` file association, bracket matching)
- Highlight queries covering SPUR core and Phase 2 syntax (`const`, `gpu_layout`, GPU shader stages, `if let`, range/or/guard patterns, contracts, and effects)

## Installing as a Dev Extension

1. Ensure `spur` (or `spur3`) is on your `PATH`.
2. Open Zed, run **Extensions: Install Dev Extension**, and select `editors/zed/`.
