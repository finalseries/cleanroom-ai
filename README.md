# cleanroom-ai
Provenance hygiene for repositories that AI coding agents write in: environment isolation recipes
and protected CI gates. Engineering workflow. **Not legal advice.**

**Not for** reimplementing someone else's copyleft project in order to relicense it. Nothing here makes that safe.

## Status
v0.1 Preview. See [Known Limitations](LIMITS.md#known-limitations).

## What this does not do
- It does not create a legal clean room. One developer on two machines is still one person who has seen both sides.
- It does not know what a model saw at runtime. The Isolation Recipes limit which sources a model can reach;
  no tool here records what a session read. Without a recipe, it vouches only for PR-level gates:
  dependency licenses and scanned diffs.
- It cannot stop a model from reproducing code memorised in training, or a human from typing an algorithm
  into the prompt. No prompt or hook removes either risk.
- The rules file for agents is a working agreement. It enforces nothing.

## Install (Rust pack)

An adopting Rust repository ends up with five things. No sync tool, no hashes:

1. the contract block from [`contract/CONTRACT.md`](contract/CONTRACT.md) in the root `AGENTS.md`
   (Claude Code users: a root `CLAUDE.md` containing `@AGENTS.md`);
2. [`packs/rust/cleanroom-gate.yml`](packs/rust/cleanroom-gate.yml) as `.github/workflows/cleanroom-gate.yml`;
3. `.github/cleanroom/`: `fetch-pr.sh`, `diff-scan.sh`, `gap-gate.sh` and `policy.txt` from [`gates/`](gates/),
   `lock-delta.sh`, `prepare-tree.sh` and `workspace-check.sh` from [`packs/rust/`](packs/rust/);
4. [`packs/rust/deny.toml`](packs/rust/deny.toml) as `deny.toml`;
5. `.github/CODEOWNERS` from [`packs/rust/CODEOWNERS.example`](packs/rust/CODEOWNERS.example),
   plus the repository settings in [`docs/INSTALL.md`](docs/INSTALL.md).

The gate runs on `pull_request_target`, so the workflow comes from the default branch. Both jobs check out
the commit the workflow came from and check the event's head commit, so the scripts and policy never come
from the pull request. It reports two required checks, `cleanroom-diff` and `cleanroom-deps`. GitHub says
that since 2026-12-02 it blocks `pull_request_target` by default in affected public repositories that have
no applicable Actions event policy; existing organisation or enterprise policies still apply. This project
therefore asks public repositories to add an Actions event policy that allows it for the gate's workflow.
[`docs/INSTALL.md`](docs/INSTALL.md) has the steps and the settings checklist.

On this repository, `main` requires a code owner's approval, and the agent pushes as a separate account
that is not a code owner. Pull requests from that account that changed owned files passed both checks and
then waited for the code owner. [`LIMITS.md`](LIMITS.md#this-repositorys-settings) has the current settings
and what was not tested.

| Read | For |
|---|---|
| [`LIMITS.md`](LIMITS.md) | what each layer vouches for, and what it does not |
| [`docs/ISOLATION.md`](docs/ISOLATION.md) | the Isolation Recipes: what a model can read while it works |
| [`docs/SPEC_HANDOFF.md`](docs/SPEC_HANDOFF.md) | the one-page checklist for specs that cross from research to implementation |
| [`docs/INSTALL.md`](docs/INSTALL.md) | installing the Rust pack and configuring the repository |

## Prior art

- **Clean-room design.** One team studies the original and writes a specification; a second team that has
  never seen the original implements from the specification alone. This repository borrows the shape of
  that process. With one developer, or one model, it does not have two parties (see `LIMITS.md`).
- **[cargo-deny](https://github.com/EmbarkStudios/cargo-deny)** checks a Rust dependency graph against a
  policy file. The Rust pack runs it through
  [cargo-deny-action](https://github.com/EmbarkStudios/cargo-deny-action).
- **[SPDX](https://spdx.dev/) and [REUSE](https://reuse.software/)** define machine-readable license and
  copyright tags in source files. The diff gate reads the license tag and the copyright notice forms
  listed in `LIMITS.md`, line by line, in every file a pull request adds or changes. It does not
  understand REUSE's `REUSE.toml`, `.license` or DEP-5 files.
- **[ScanCode Toolkit](https://github.com/aboutcode-org/scancode-toolkit)** detects licenses and copyrights
  across a whole codebase. It is far broader than the line patterns the diff gate uses; run it if you need
  a full audit.

## License

Licensed under either of

- Apache License, Version 2.0 ([`LICENSE-APACHE`](LICENSE-APACHE))
- MIT license ([`LICENSE-MIT`](LICENSE-MIT))

at your option.

Unless you explicitly state otherwise, any contribution intentionally submitted for inclusion in the work
by you, as defined in the Apache-2.0 license, shall be dual licensed as above, without any additional terms
or conditions.
