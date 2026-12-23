# cleanroom-ai · v2

Keep research separate from AI-assisted implementation. Hand over a short,
cited spec and check changed files and Rust dependencies on every pull request.

This is an engineering workflow. It cannot establish a legal clean room, prove
what a model read or make relicensing a copyleft project safe. **Not legal advice.**

## Where do I start?

- **I write specs** — [Choose Black-box or Derived on side A](docs/A_SIDE.md).
- **I implement** — [Start on side B](docs/B_SIDE.md) with the [isolation recipes](docs/ISOLATION.md).
- **I maintain a repository** — [Install the Rust pack](docs/INSTALL.md).

| Profile | When | Review and tests |
|---|---|---|
| Lite | No changed path matches `strict` | Half-page sketch, one independent diff reviewer, primary toolchain unit tests |
| Strict | Any `strict` match | Full state model, multiple review models, two toolchains on clean copies, mutation tests |

Both profiles use the same required checks. List every changed `sealed` path
in the PR. [Routine changes and hard red lines](docs/B_SIDE.md#check-sealed-files-before-editing)
have different review requirements. A human merges every PR unless a maintainer
enables [Lite conditional auto-merge](docs/AUTO_MERGE.md). A human always merges Strict work.

## Install the Rust pack

1. Put the [contract](contract/CONTRACT.md) in root `AGENTS.md`. For Claude Code add `@AGENTS.md` to root `CLAUDE.md`.
2. Copy [cleanroom-gate.yml](packs/rust/cleanroom-gate.yml) and [cleanroom-diff.yml](packs/rust/cleanroom-diff.yml) to `.github/workflows/`.
3. Copy [gates/](gates/) and the three [Rust pack](packs/rust/) shell scripts into `.github/cleanroom/`.
4. Install [deny.toml](packs/rust/deny.toml) at the root and adapt [CODEOWNERS](packs/rust/CODEOWNERS.example) in `.github/`.
5. Follow the [settings checklist](docs/INSTALL.md#protect-the-default-branch). Allow both workflow paths for `pull_request_target`. Require `cleanroom-diff` and `cleanroom-deps`.

The optional [Windows desktop pack](packs/windows-desktop/DESKTOP_TESTING.md)
covers test isolation and a [short smoke checklist](packs/windows-desktop/SMOKE.md).
Read the [guarantees and limitations](LIMITS.md) before relying on the checks.

## License

Licensed under either of

- Apache License, Version 2.0 ([`LICENSE-APACHE`](LICENSE-APACHE))
- MIT license ([`LICENSE-MIT`](LICENSE-MIT))

at your option.

Unless you explicitly state otherwise, any contribution intentionally submitted for inclusion in the work
by you, as defined in the Apache-2.0 license, shall be dual licensed as above, without any additional terms
or conditions.
