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

## Verification status

The design behind v0.1 left the following open until an end-to-end run against real pull requests.
Until this section says otherwise, treat each item as unverified:

1. cargo-deny accepting `--config` in the position the workflow uses, and this `deny.toml` against the
   cargo-deny version the action ships.
2. Which working directory cargo-deny gives `cargo metadata`. `prepare-tree.sh` removes the pull request's
   `.cargo/` either way.
3. Whether a `rust-toolchain.toml` in the pull request tree can change the toolchain the action runs.
   `prepare-tree.sh` removes it either way.
4. The one-shot credential fetch of the pull request head on a private repository.
5. Whether a bare `Cargo.toml` line in `CODEOWNERS` matches at every depth.
6. GitHub plan limits for rulesets and code-owner enforcement on private repositories, and whether a
   ruleset can restrict merge methods.
