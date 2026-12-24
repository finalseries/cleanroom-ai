# Lite conditional auto-merge

Opt-in. Without it a human merges every pull request. With it, an agent may merge a
Lite pull request from a `git worktree` branch into `main` after an independent review
and green checks. No `dev` branch is needed. A hard red line stops the merge until a
human approves that commit.

## Decide whether to use it

| Project or profile | Who merges into `main` |
|---|---|
| Strict, any project | A human. The guard fails every PR that touches a `strict` path. |
| Lite, `main` releases nothing by itself: desktop programs, browser extensions | A human, or auto-merge if you opt in before work starts |
| Lite, `main` deploys automatically | A human. An optional `dev` branch can take automatic merges instead. |

Human attention moves to two later points: the smoke checklist when a module is complete
([Windows desktop](../packs/windows-desktop/SMOKE.md)) and the release tag, which a
human creates by hand. Start packaging and store uploads from that tag only.

## What stops a merge

Reviewers classify changes by [Routine and Hard red line](B_SIDE.md#check-sealed-files-before-editing).
CI enforces the part a pattern can recognise:

| Rule set | Hard red lines |
|---|---|
| Every project: [redline-common.txt](../packs/redline/redline-common.txt) | `strict` paths, `specs/` except `GAPS.md`, `.github/` and gate scripts, agent rules, git configuration, key files and credentials, deleted or renamed test files |
| [redline-browser-extension.txt](../packs/redline/redline-browser-extension.txt) | Package manifests and lockfiles, build and test configuration, the extension manifest, skipped or removed tests and assertions, new network calls |
| [redline-rust-desktop.txt](../packs/redline/redline-rust-desktop.txt) | Cargo files, build scripts and toolchain, installers, Windows manifests and signing scripts, ignored or removed tests and assertions, system hooks, elevation, new network calls outside test code |

Add `path` lines for what no pattern can know: the files that define persisted formats,
data deletion, hooks and signing in your project. The guard reads added lines and paths,
so it also stops some harmless changes. Approve those, or have a code owner narrow the rule.
When most pull requests stop, these keys stop fewer of them. The shipped rule sets do not use them:

- `lock` in place of a `path` rule for `Cargo.toml` and `Cargo.lock` stops only a new third-party package or a new source.
  Take both files out of `CODEOWNERS` too, or they still wait for their owner.
- `keep-total` in place of `keep` lets tests and assertions move between files. Add `keep-total-files` for
  your source files, or a line in a document counts too.
- `release` in place of `path` lists the change in the job and lets it merge. Use it only if a human reads the list before each release.

## Install

Start from a working [installation](INSTALL.md).

1. Copy [redline-guard.yml](../packs/redline/redline-guard.yml) to `.github/workflows/`. Set `REDLINE_PROJECT` to `rust-desktop` or `browser-extension`.
2. Copy [redline-guard.sh](../packs/redline/redline-guard.sh), `redline-common.txt` and the chosen rule set to `.github/cleanroom/`. Make the script executable in git.
3. Add an `approver <login>` line for each human approver. Without one, nothing can be approved.
4. Append [contract/AUTO_MERGE.md](../contract/AUTO_MERGE.md) to root `AGENTS.md`. Add the project's test jobs to its `CHECKS` line. For an extension remove `cleanroom-deps`.
5. Create the label `redline-approved`.
6. Allow `.github/workflows/redline-guard.yml` for `pull_request_target` in the [Actions policy](INSTALL.md#protect-the-default-branch).

The agent needs **its own GitHub account**. The guard compares the login that added the
label with the approver list. An agent using your login can approve its own red lines.

A browser extension has no Cargo workspace, so install `cleanroom-diff` without
`cleanroom-deps`. No gate then checks npm licenses. Check them when you approve a
lockfile change.

### With enforced rules

Rulesets must be enforced for your plan and repository visibility. Change the
[default settings](INSTALL.md#protect-the-default-branch) as follows and keep the rest:

- [ ] Require `redline-guard` **and the project's own test jobs** as well. The cleanroom
  checks run no project tests, and auto-merge waits only for required checks.
- [ ] Set required approvals to 0 and turn off approval of the latest push. Keep
  code-owner review and dismissal of stale approvals on.
- [ ] Turn on **Allow auto-merge** and **Automatically delete head branches**.
- [ ] Prove it with three test PRs from the agent account. A routine change merges with
  no human. A change to an owned file waits for its code owner. A hard red line stays
  blocked after the agent adds the label itself. GitHub's documentation does not say how
  code-owner review behaves with 0 approvals, so rely on this result.

A red line in an owned file needs both a code-owner review and the label.

### Without enforced rules

On GitHub Free, a private repository has no enforced rules or native auto-merge. The
contract block then has the agent wait for the named checks and merge that exact commit
itself. Nothing on GitHub stops an agent that ignores the block. Use this route only
where you accept that.

## Approve a hard red line

1. Read the findings in the `redline-guard` job summary and review the diff at that commit.
2. From an approver account add `redline-approved`, on its own and after any other label.
   The new run passes and records who approved which commit.
3. After any later push, review again, remove the label and add it again.

With auto-merge already on, approval lets the PR merge as soon as the checks pass.
To take an approval back, close the PR. Removing the label may come too late.
See the [limits](../LIMITS.md#known-limitations).
