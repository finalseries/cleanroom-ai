# Limits

cleanroom-ai is an engineering workflow. **Not legal advice.** This page says what each layer vouches for
and what it does not. If a layer is not listed as vouching for something, assume it does not.

## The memorisation statement

No layer in this repository can tell whether a model reproduces code it memorised in training, or whether a
person typed a reference algorithm into a prompt. The gates see only what is marked: license and copyright
tags, well-known license text, manifests and lockfiles. Unmarked code passes them. The Isolation Recipes
limit what a model can reach during a session; nothing here records what it actually read, and they say
nothing about what it learned before.

## What each layer vouches for

| Layer | Vouches for | Does not vouch for |
|---|---|---|
| Working agreement (the contract block in `AGENTS.md`) | Nothing. It tells the agent what is expected. | Any behaviour of any agent. |
| Event binding (`fetch-pr.sh`) | Both jobs ran the scripts and policy of the commit the workflow itself came from (`github.workflow_sha`) against exactly the event's head commit, and `cleanroom-diff` passed only if that head contains that commit. | That the workflow commit is still the current `main` at merge time; that comes from the "up to date" rule below. |
| Diff gate (`diff-scan.sh`) | In every file the pull request adds or changes, read whole at the head: each SPDX license tag's value is exactly one of the expressions `policy.txt` lists (after removing blanks and at most one `*/`, `-->` or backtick at the end; nothing is parsed); no copyright holder outside `policy.txt`; none of the license-text phrases it looks for outside the license files `policy.txt` names; the file is UTF-8 text. No new file under `vendor/`, `third_party/` and similar directories. No `Cargo.lock` outside the cargo root, and no `Cargo.toml` outside it or that is not a regular file (by path and mode only). A git error fails the job. | Code copied without such marks. License text that is paraphrased, reformatted or wrapped differently from the phrases it looks for. Files the pull request does not change. Anything in a file `policy.txt` exempts. |
| Gap gate (`gap-gate.sh`) | The pull request's tree holds no `GAP-<nn>` marker outside `specs/`. `specs/GAPS.md`, when present, is a regular UTF-8 file in the template's format with no open entry, and each resolved entry names a requirement id that occurs in `specs/`. | That the answer in `specs/` is right. The reviewer reads the `GAPS.md` diff. |
| Dependency gate (`cleanroom-deps`) | The pull request's tree has no symlink or gitlink that `policy.txt` does not allow. With its `.cargo/`, `rust-toolchain*` and `deny.toml` removed, `cargo metadata` (the same pinned toolchain as cargo-deny) shows every `Cargo.toml` in it is the root manifest or a member of the checked workspace, and that workspace's dependency graph, resolved with the base commit's `deny.toml`, passes cargo-deny's `licenses`, `sources` and `bans` checks. | Security advisories (left out of the required gate). Whether a crate's declared license is accurate. What cargo reads from the network or from the base checkout while it resolves; `workspace-check.sh` reads workspace members only (`--no-deps`), so a path dependency or `[patch]` override that points outside the pull request tree is seen only by cargo-deny, which reads the whole job directory. |
| Lock delta (`lock-delta.sh`) | Nothing; it reports, for the reviewer, the crates whose name, version or source changed in `Cargo.lock`. A lockfile it cannot read (git error, not a regular file, not UTF-8, a `[[package]]` entry without `name` or `version`, or such a line not in cargo's `key = "value"` form) fails the job; no lockfile counts as no crates. | That every lockfile change is listed: checksums, dependency lists and everything outside those three lines are not compared or validated as TOML. |
| Code-owner review and the ruleset | Only when the ruleset requires code-owner review and the agent pushes as an identity that is not a code owner: a human code owner approved changes to the gate, its policy, `specs/`, manifests and tool configuration. With "up to date" required: nothing reached `main` without both checks passing on a head that contained the current `main`. | Anything about code-owner approval while that review is off, as it is on this repository now (see below). Anything, if the repository's plan does not enforce rulesets. See `docs/INSTALL.md`. |
| Isolation Recipes (`docs/ISOLATION.md`) | Which sources the implementing model could reach during a session, as far as the recipe was followed. | What the model actually read; no tool here records it. The model's training data. A recipe nobody followed. |

## A PR the checks pass may still need review

The gate does not reject a pull request that changes `.cargo/`, `rust-toolchain*`, `deny.toml`, the workflow
or the gate scripts. It runs the base commit's copies and ignores the pull request's. The change itself is
held by code-owner review. Without required code-owner review, such a change can merge with green checks and
take effect on the next pull request. **That is the case on this repository today.**

## This repository's settings

Read back from the GitHub API on 2026-12-03, after the round-1 fixes:

- Ruleset "cleanroom main" on `refs/heads/main`: active, empty bypass list.
- Pull request required, with 0 required approvals, **code-owner review off**, approval of the most recent
  push off, stale approvals dismissed on push, squash the only allowed merge method.
- Required checks `cleanroom-diff` and `cleanroom-deps`, source GitHub Actions; branches must be up to
  date before merging.
- Force pushes blocked. Repository setting: squash merging only.
- Actions event policy "cleanroom gate: allow pull_request_target" (added 2026-12-03; before that the
  repository had no Actions policy): active, workflow path `.github/workflows/cleanroom-gate.yml` only,
  allowed events `pull_request_target` only.

Code-owner review stays off until a separate non-owner account exists to push the agent's work: with the
only code owner as the author, turning it on would block every pull request (see `docs/INSTALL.md`,
section 4). Until then, a pull request from anyone with write access that changes the gate, its policy or
tool configuration can merge once both checks pass.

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
   pull request passed and one adding a dependency off the allowlist failed on `licenses`. This shows the
   fetch works; it does not show that the runner holds no other credential on disk.
5. **A bare `Cargo.toml` line matched a nested manifest.** GitHub labelled
   `packs/rust/fixture/crates/x/Cargo.toml` "Owned by ... (from CODEOWNERS line 6)", the bare `Cargo.toml`
   line ([#10](https://github.com/finalseries/cleanroom-ai/pull/10)), and the `.cargo/` line matched both
   `.cargo/config.toml` and `packs/rust/fixture/.cargo/config.toml`. Only these paths were observed; other
   depths were not tested.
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
- **When the author was the only code owner, GitHub did not request a code-owner review.** With "Require
  review from Code Owners" on and zero required approvals, pull requests by the code owner that changed
  owned files stayed mergeable. Whether the cause was the author or the zero-approval setting, and whether
  a pull request from a non-owner is held, were not tested, because no second account existed.

## Round-1 fixes, checked on 2026-12-03

[`tests/gates.sh`](tests/gates.sh) builds throwaway git repositories and runs the gate scripts against them;
the `gate-tests` workflow runs it on every pull request (not a required check). On Ubuntu it passed all 38
cases with the current scripts. Run against the scripts as they were before these fixes, it failed 25,
every case the fixes target, and passed the 13 that check unchanged behaviour
([#21](https://github.com/finalseries/cleanroom-ai/pull/21)).

Pull requests opened against the gate on GitHub, each closed unmerged:

| Pull request | Change | Result (job log) |
|---|---|---|
| [#16](https://github.com/finalseries/cleanroom-ai/pull/16) | `SPDX-License-Identifier` followed by `MIT, GPL-3.0-only` | `cleanroom-diff` failed: `[spdx] SPDX license expression cannot be parsed` |
| [#17](https://github.com/finalseries/cleanroom-ai/pull/17) | `GAPS.md` with an open entry under a level-3 heading, then under a non-entry section | `cleanroom-diff` failed in `gap-gate`: "gap id before the first entry heading", then "not an entry heading" |
| [#18](https://github.com/finalseries/cleanroom-ai/pull/18) | a crate under the cargo root that is not a workspace member | `cleanroom-deps` failed: `[workspace-member]`; cargo-deny did not run |
| [#19](https://github.com/finalseries/cleanroom-ai/pull/19) | `.cargo` committed as a symlink | `cleanroom-deps` failed: `prepare-tree` "rejected: symlink", before checkout |
| [#20](https://github.com/finalseries/cleanroom-ai/pull/20) | a clean change | both checks passed |

In each run, both jobs logged the event's base commit as checked out and the fetched head as matching the
event.

## Round-2 fixes, checked on 2026-12-03

The diff gate now scans every file a pull request adds or changes in full and compares each SPDX tag's
value with the `spdx` lines of `policy.txt` as exact strings; it no longer parses patches or license
expressions. `lock-delta.sh` fails on a lockfile it cannot read. Both jobs check out the commit the workflow
came from, and `cleanroom-diff` requires the head to contain it. Both cargo steps use Rust 1.85.0
([#23](https://github.com/finalseries/cleanroom-ai/pull/23)).

`tests/gates.sh` passed all 52 cases on Ubuntu. Against the scripts as they were before these fixes it
failed 25 and passed 25; among the failures, a lower-case operator, a disallowed line on an untouched line
of a changed file, an unreadable or malformed lockfile, and a head that does not contain the base were all
accepted with exit status 0 ([#29](https://github.com/finalseries/cleanroom-ai/pull/29)).

Pull requests opened against the gate on GitHub, each closed unmerged:

| Pull request | Change | Result (job log) |
|---|---|---|
| [#24](https://github.com/finalseries/cleanroom-ai/pull/24) | SPDX tag with the value `MIT or Apache-2.0` | `cleanroom-diff` failed: `[spdx]` "value is not exactly an expression policy.txt allows" |
| [#25](https://github.com/finalseries/cleanroom-ai/pull/25) | SPDX tag with a value off the policy | `cleanroom-diff` failed: `[spdx]`, same message, quoting the value |
| [#26](https://github.com/finalseries/cleanroom-ai/pull/26) | `Cargo.lock` package entry without a `version` line | `cleanroom-diff` failed in `lock-delta`: "entry without a name or version line"; `cleanroom-deps` also failed, in cargo-deny: cargo could not parse the lockfile |
| [#27](https://github.com/finalseries/cleanroom-ai/pull/27) | a clean change | both checks passed; then see below |
| [#28](https://github.com/finalseries/cleanroom-ai/pull/28) | a file whose last line has no newline | both checks passed; then see below |

The "up to date" rule, after `main` moved ([#30](https://github.com/finalseries/cleanroom-ai/pull/30)
merged while #27 was green): GitHub listed #27 as behind, and a squash merge of its old head through the
API was refused with "Repository rule violations found. 2 of 2 required status checks are expected."
After "Update branch", both jobs logged the new `main` as the workflow commit, the same value as the
event's `pull_request.base.sha`, and the new head, and both passed.

The event's base and the workflow commit can differ. #28 was closed and reopened after `main` moved,
without updating its branch. The event's `pull_request.base.sha` was the old `main`; the workflow commit
was the new one. `cleanroom-diff` checked out the workflow commit and failed: the head did not contain it.

Before this repository had an Actions event policy, the `cleanroom` run for #23 ended with
`startup_failure` and no jobs, and neither required check appeared; see `docs/INSTALL.md`.

Still open after round 2:

- Code-owner approval (see "This repository's settings").
- `workspace-check.sh` reads workspace members only (`cargo metadata --no-deps`), and cargo-deny runs in a
  container that sees the whole job directory, so the two steps do not share one path boundary for path
  dependencies and `[patch]` overrides. Giving them one would mean running cargo-deny outside the action.
- A pull request where the real `cleanroom-diff` or `cleanroom-deps` job is never created is not tested
  against an impostor check of the same name.
- The gap gate searches the head tree for markers as bytes; files in other text encodings are not decoded.
- The cargo-deny archive the action downloads is not checked against a hash (see above).
- `lock-delta.sh` reads three line types of `Cargo.lock`, not TOML.
