# Kitchen: Rust

Verified against the Cargo, Clippy, cargo-nextest, and cargo-deny docs (December 2026). Check the installed versions' docs before changing this setup.

## Tools

| Tool | Catches |
|---|---|
| rustfmt (`cargo fmt`) | formatting |
| Clippy, with the `pedantic` group and `-D warnings` | bugs, unidiomatic code, needless clones, `unwrap` in library code |
| cargo-nextest | behavior, faster and isolated per test |
| cargo-deny | vulnerable crates (RustSec), licenses outside the allow list, duplicate versions |

## Setup

1. Install the tools: `rustup component add rustfmt clippy`, and, after asking the user (machine tools), `cargo install --locked cargo-nextest cargo-deny`, then `cargo deny init` and set the license allow list in `deny.toml` (MIT, Apache-2.0, BSD-2-Clause, BSD-3-Clause, ISC, Unicode-3.0).
2. Lints in `Cargo.toml` (or `[workspace.lints]` in a workspace, with `lints.workspace = true` in each crate):
   ```toml
   [lints.rust]
   unsafe_code = "forbid"

   [lints.clippy]
   pedantic = { level = "warn", priority = -1 }
   unwrap_used = "warn"
   expect_used = "warn"
   missing_errors_doc = "allow"
   missing_panics_doc = "allow"
   ```
   And `clippy.toml`: `allow-unwrap-in-tests = true` and `allow-expect-in-tests = true`, so tests may unwrap. The two `missing_*_doc` lints are off because they demand doc comments; a published crate can turn them back on.
3. One check command, in a `Makefile` or `justfile`:
   - check: `cargo fmt --check && cargo clippy --all-targets --all-features -- -D warnings && cargo nextest run && cargo test --doc && cargo deny check`
   - fast check: `cargo clippy --all-targets -- -D warnings && cargo nextest run`
4. Name both in the project's `AGENTS.md` (`**Check:**` and `**Fast check:**`).
5. Prove it: add an `.unwrap()` in library code, an unused function, and an unformatted line; the check must fail. Revert them.

## What this enforces, and what stays with you

- No `unsafe`, no silent `unwrap`, and warnings are errors.
- Still on you: typed errors with `thiserror` in libraries and `anyhow` only in binaries, newtypes for domain values (`principles/type-discipline.md`), and integration tests in `tests/` through the public API.
