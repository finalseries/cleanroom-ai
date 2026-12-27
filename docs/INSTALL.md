# Install the Rust pack

Read the [limits](../LIMITS.md) first. This pack assumes a single Cargo workspace
and a GitHub plan that enforces required checks and code-owner review.

## Copy the files

| Source | Destination |
|---|---|
| [Contract](../contract/CONTRACT.md) | Root `AGENTS.md`. For Claude Code put `@AGENTS.md` in root `CLAUDE.md`. |
| [cleanroom-gate.yml](../packs/rust/cleanroom-gate.yml) and [cleanroom-diff.yml](../packs/rust/cleanroom-diff.yml) | `.github/workflows/`, keeping both file names |
| [gates/](../gates/) and [Rust pack](../packs/rust/) scripts `lock-delta.sh`, `prepare-tree.sh`, `workspace-check.sh` | `.github/cleanroom/`, including `policy.txt` |
| [deny.toml](../packs/rust/deny.toml) | Root `deny.toml`. Review allowed licenses. |
| [CODEOWNERS.example](../packs/rust/CODEOWNERS.example) | `.github/CODEOWNERS`. Replace `@owner` with human owners who have write access. |
| Optional [spec](../templates/specs/SPEC.md), [gap log](../templates/specs/GAPS.md) and [PR template](../templates/pull_request_template.md) | `specs/SPEC.md`, `specs/GAPS.md` and `.github/pull_request_template.md` |

In **both** workflows set the branch filter to the default branch and
`CLEANROOM_CARGO_ROOT` to the workspace directory relative to the repository root.
The pack uses `.` and this repository uses `packs/rust/fixture`. Keep every manifest
inside that workspace. The Ubuntu runner needs Bash, git, awk, iconv, jq, rustup and Cargo.

Add `.github/cleanroom/*.sh text eol=lf` to `.gitattributes`, stage the files and run
`git update-index --chmod=+x .github/cleanroom/*.sh`. Check for `i/lf` with
`git ls-files --eol .github/cleanroom/`. From this project, test installed scripts
with `tests/gates.sh <path-to-installed-gate-directory>` on Linux. Repeat after updates.

## Configure policy

Edit the installed [policy](../gates/policy.txt) with a code owner. List exact SPDX
expressions, allowed holders and license files. Each added or modified file is scanned
in full. Reserve `exempt` for reviewed content and layout exceptions, such as binary
files. Review `allow-symlink` and `allow-gitlink` separately.

To enable either declaration check, add literal repository-relative paths, one per
line. A trailing slash covers the whole directory. No wildcard expansion occurs.

```text
sealed src/store.rs
sealed src/hooks/
strict src/hooks/
strict src/update/sign.rs
```

With no lines for a key its check is off. A matching `sealed` file must appear by
path in the PR body, even if exempt or deleted. List both matching names on a rename.
Any `strict` match requires `Profile: Strict`. Otherwise declare `Profile: Lite`.
See [B-side review rules](B_SIDE.md). The base policy applies until the new one lands.

## Protect the default branch

For a new installation, land the files together before requiring their checks.
Start with no open gaps or code markers. For an upgrade, keep protections active
and allow the additional workflow path before landing the change.

- [ ] In **Settings → Actions → Policies**, check inherited policies. For public
  repositories, allow [pull_request_target](https://docs.github.com/en/actions/reference/security/securely-using-pull_request_target)
  with an active event policy scoped to **both** `.github/workflows/cleanroom-gate.yml`
  and `.github/workflows/cleanroom-diff.yml`. Restrict the allowed events there to
  `pull_request_target`. A blocked workflow can end in `startup_failure` with no jobs.
- [ ] Open a clean PR. Confirm both job names appear and pass. Both workflows use
  the default branch's files. Only the diff workflow also receives `edited`.
- [ ] Under **Settings → Rules → Rulesets**, require both `cleanroom-diff` and
  `cleanroom-deps` from GitHub Actions, with branches up to date. Block force pushes,
  leave bypass empty and use squash only so intermediate commits stay out of history.
- [ ] Require a PR, at least one approval, code-owner review and approval of the
  latest reviewable push. Dismiss stale approvals on push.
- [ ] Use a separate non-admin agent account with write access outside CODEOWNERS.
  Give its token Contents and Pull requests write access only, without Workflows
  or Administration. Keep it in a password manager and inject it only for the command
  that needs it. A token owned by the sole reviewer cannot provide independent review.
- [ ] Confirm an owned-file PR from the agent stays blocked for code-owner review
  after green checks. Verify that its token cannot push workflow changes. Close test
  PRs unmerged and delete the test branches.

For Lite work, [conditional auto-merge](AUTO_MERGE.md) is an opt-in addition that
replaces the approval on every PR with a third check, `redline-guard`.

## Read a failure

- **Binding** — `fetch-pr.sh` checks the workflow commit and event head. Wait for
  the new run after a push. Update a head that lacks the current base.
- **Diff** — read each `finding:` and its file annotation. Check the
  [notice forms](../LIMITS.md#which-copyright-notices-the-diff-gate-reads), encoding,
  vendored paths and Cargo layout. For `sealed` or `strict`, fix the PR description.
  An edit runs only `cleanroom-diff` and leaves the dependency result in place.
  The step summary lists sealed paths, declared profile and the lock delta.
- **Gaps** — follow the gap template and remove answered markers. The entire head tree is checked.
- **Red lines** — with auto-merge installed, a human [reviews and approves](AUTO_MERGE.md#approve-a-hard-red-line)
  the listed changes and reruns the failed job. Exit status 2 means a rule file, the event
  or the PR's reviews could not be read.
- **Dependencies** — inspect rejected links, workspace membership and cargo-deny
  output. Correct the tree and push a commit. A body edit cannot resolve this failure.

Both jobs use read-only contents access. The diff job reads git objects. The dependency
job uses a checkout without persisted credentials, passes a token to a single fetch,
and removes PR tool configuration before Cargo runs. See [Known Limitations](../LIMITS.md#known-limitations).
