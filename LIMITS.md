# Limits

cleanroom-ai is an engineering workflow. **Not legal advice.** This page says what each layer vouches for
and what it does not. If a layer is not listed as vouching for something, assume it does not.

## The memorisation statement

No layer in this repository can tell whether a model reproduces code it memorised in training, or whether a
person typed a reference algorithm into a prompt. The gates see only what is marked: license and copyright
tags, well-known license text, manifests and lockfiles. Unmarked code passes them. The Isolation Recipes
limit what a model can read during a session; they say nothing about what it learned before.

## What each layer vouches for

| Layer | Vouches for | Does not vouch for |
|---|---|---|
| Working agreement (the contract block in `AGENTS.md`) | Nothing. It tells the agent what is expected. | Any behaviour of any agent. |
| Diff gate (`diff-scan.sh`) | Lines the pull request adds carry no SPDX license id and no copyright holder outside `policy.txt`, and none of the license-text phrases it looks for outside the license files `policy.txt` names. No new file under `vendor/`, `third_party/` and similar directories. The Cargo layout has one workspace and one lockfile, both at the cargo root. | Code copied without such marks. License text that is paraphrased, reformatted or wrapped differently from the phrases it looks for. Anything in a file `policy.txt` exempts. |
| Gap gate (`gap-gate.sh`) | `main` holds no `GAP-<nn>` marker outside `specs/` and no open entry in `specs/GAPS.md`. A resolved entry names a requirement id that occurs in `specs/`. | That the answer in `specs/` is right. The reviewer reads the `GAPS.md` diff. |
| Dependency gate (`cleanroom-deps`, cargo-deny) | The pull request's dependency graph, resolved with the base branch's `deny.toml` and with the pull request's `.cargo/`, `rust-toolchain*` and `deny.toml` removed, passes the `licenses`, `sources` and `bans` checks. | Security advisories (left out of the required gate). Whether a crate's declared license is accurate. |
| Lock delta (`lock-delta.sh`) | Nothing; it prints the crates added, removed and changed in `Cargo.lock` for the reviewer. | |
| Code-owner review and the ruleset | A human code owner approved changes to the gate, its policy, `specs/`, manifests and tool configuration, and nothing reached `main` without passing both checks. | Anything, if the agent pushes as a code owner, or if the repository's plan does not enforce rulesets. See `docs/INSTALL.md`. |
| Isolation Recipes (`docs/ISOLATION.md`) | What the implementing model could reach during a session, as far as the recipe was followed. | The model's training data. A recipe nobody followed. |

## A PR the checks pass may still need review

The gate does not reject a pull request that changes `.cargo/`, `rust-toolchain*`, `deny.toml`, the workflow
or the gate scripts. It runs the base branch's copies and ignores the pull request's. The change itself is
held by code-owner review. Without required code-owner review, such a change can merge with green checks and
take effect on the next pull request.

## What the pinned actions fetch

Both actions are pinned by full commit SHA. `cargo-deny-action` is a Docker action: at the pinned commit its
Dockerfile starts from a `rust` image pinned by digest, and on every run downloads the cargo-deny release
archive for a fixed version with `curl`, without checking a hash. Pinning the action's commit fixes that
Dockerfile, not the bytes of the downloaded archive.

## Verification status

The design behind v0.1 left six questions open until an end-to-end run against real pull requests. The run
on 2026-12-03 used the pinned `actions/checkout` v7.0.1 and `cargo-deny-action` v2.1.5 (which ships
cargo-deny 0.22.2). Pull request numbers below are in this repository; "private test repository" is a
separate private repository with the pack installed at its root.

1. **`--config` position: the design was wrong; fixed.** cargo-deny 0.22.2 rejects `--config` after the
   check names ("unexpected argument '--config' found"). It is a top-level option, so the workflow passes it
   in the action's `arguments` input. With that, this `deny.toml` loads and is enforced: pull requests
   [#2](https://github.com/finalseries/cleanroom-ai/pull/2) and
   [#8](https://github.com/finalseries/cleanroom-ai/pull/8) failed on `licenses`,
   [#3](https://github.com/finalseries/cleanroom-ai/pull/3) on `sources`, and
   [#1](https://github.com/finalseries/cleanroom-ai/pull/1) passed.
2. **The pull request's `.cargo/` is read if it is not removed.** In a test that skipped `prepare-tree.sh`,
   a `.cargo/config.toml` next to the manifest was read and the program it named as `build.rustc` ran.
   With `prepare-tree.sh`, the same kind of file never ran
   ([#7](https://github.com/finalseries/cleanroom-ai/pull/7)).
3. **A `rust-toolchain.toml` in the tree changes the toolchain if it is not removed.** In tests that skipped
   `prepare-tree.sh`, a toolchain file pointing at a directory in the tree made the action run that
   directory's `cargo` and `rustc`, and a toolchain file naming another channel made the action install
   and use that channel. `prepare-tree.sh` removes these files.
4. **The one-shot credential fetch works on a private repository.** In the private test repository,
   `cleanroom-deps` fetched the pull request head with the job token passed to that one command; a clean
   pull request passed and one adding a dependency off the allowlist failed on `licenses`.
5. **A bare `Cargo.toml` line matches at any depth.** GitHub labels
   `packs/rust/fixture/crates/x/Cargo.toml` "Owned by ... (from CODEOWNERS line 6)", the bare `Cargo.toml`
   line ([#10](https://github.com/finalseries/cleanroom-ai/pull/10)). The `.cargo/` line matched both
   `.cargo/config.toml` and `packs/rust/fixture/.cargo/config.toml`.
6. **Plan limits: on the GitHub Free plan, a private repository gets no ruleset and no branch protection.**
   Creating either for the private test repository failed with "Upgrade to GitHub Pro or make this
   repository public to enable this feature". GitHub's pricing page lists repository rules and code owners
   for public repositories only on Free. On such a repository the gate is advisory. A ruleset can restrict
   merge methods: with only squash allowed in the ruleset, GitHub refused merge-commit and rebase merges
   of [#12](https://github.com/finalseries/cleanroom-ai/pull/12) while the repository setting still allowed
   them.

Also observed in the run:

- **A second workflow with a job named `cleanroom-diff` did not satisfy the required check.** In
  [#9](https://github.com/finalseries/cleanroom-ai/pull/9) the impostor job passed two minutes after the
  real `cleanroom-diff` failed; GitHub listed both as required and kept the pull request blocked. Not
  tested: a pull request where the real job never runs. Keep the job names unique and `.github/` owned.
- **When the author is the only code owner, GitHub did not ask for a code-owner review.** With "Require
  review from Code Owners" on and zero required approvals, pull requests by the code owner that changed
  owned files stayed mergeable. Whether a pull request from a non-owner is held was not tested, because no
  second account existed. See the agent identity section of `docs/INSTALL.md`.
