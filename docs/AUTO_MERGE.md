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
5. Allow `.github/workflows/redline-guard.yml` for `pull_request_target` in the [Actions policy](INSTALL.md#protect-the-default-branch).

The agent needs **its own GitHub account**, and it is never an approver. A hard red line
is approved with an ordinary review approval from an approver account, and GitHub does not
let an account approve its own pull request. A pull request opened from an approver's
login therefore can never pass a red line, and an agent using that login would be the one
approving. The agent must not press Approve from any account.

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
  blocked until you approve the PR and rerun the failed job, and passes then. GitHub's
  documentation does not say how code-owner review behaves with 0 approvals, so rely on
  this result.

A red line in an owned file needs a code-owner review and an approver's approval. One
approval from an approver who is also the code owner covers both.

### Without enforced rules

On GitHub Free, a private repository has no enforced rules or native auto-merge. The
contract block then has the agent wait for the named checks and merge that exact commit
itself. Nothing on GitHub stops an agent that ignores the block. Use this route only
where you accept that.

## Approve a hard red line

1. Read the findings in the `redline-guard` job summary and review the diff at that commit.
2. From an approver account approve the PR once: **Review changes**, **Approve**. The
   approval is for the head commit you reviewed. The guard reads the PR's reviews and
   passes when an approver's latest state-setting review (approved, changes requested
   or dismissed) is an approval of exactly that head. A later comment changes nothing.
3. An approval does not start a run. Rerun the failed one, as the job log and summary say:

   ```bash
   gh run rerun <run id> --failed
   ```

   GitHub allows a rerun for 30 days. The rerun checks the same head with the same rules
   as the original run, so if `main` changed `.github/` in between, have the branch
   updated instead, which needs a new approval anyway.
4. After any later push the head is new and the approval does not cover it. Review the new
   commit, approve again and rerun the new failed run.

With auto-merge already on, approval and a green rerun let the PR merge as soon as the
other checks pass. Before the rerun, dismissing the approval or requesting changes takes it
back. After it, close the PR. See the [limits](../LIMITS.md#known-limitations).

## Upgrade from the label

Until December 2026 the guard passed a red line when an approver added the label
`redline-approved` in the same event. To move a project to review approvals:

1. Replace `.github/workflows/redline-guard.yml`, `.github/cleanroom/redline-guard.sh` and
   the comment at the top of `.github/cleanroom/redline-common.txt` with the current pack
   files. Keep your `approver` and rule lines. The workflow gains `pull-requests: read`
   and loses the `labeled` and `unlabeled` events; the step gets the job's own token.
2. Replace the auto-merge block in `AGENTS.md` with the current [contract/AUTO_MERGE.md](../contract/AUTO_MERGE.md).
3. Delete the label `redline-approved`. It no longer does anything. An open PR that
   carries it needs a review approval of its head and a rerun instead.
4. Check that no PR is opened from an approver's account, or its red lines can never be
   approved.
