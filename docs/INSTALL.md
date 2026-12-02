# Installing the Rust pack

Engineering workflow. **Not legal advice.** Read [`LIMITS.md`](../LIMITS.md) first: the gate vouches for
less than its name suggests.

## Before you start

- The repository's default branch is `main`. The workflow triggers on `pull_request_target` for pull
  requests into `main`, and `pull_request_target` runs the workflow from the default branch. If your
  default branch has another name, change `branches: [main]` in the workflow.
- The Cargo workspace root is the repository root. If it is not, set `CLEANROOM_CARGO_ROOT` in the
  workflow to the directory that holds the root `Cargo.toml` (this repository does that for its fixture
  in `packs/rust/fixture/`). Every `Cargo.toml` must then live under that directory and be a member of
  that workspace.
- The runner is `ubuntu-latest`. The scripts need bash, git, a POSIX awk, GNU sed and iconv;
  `workspace-check.sh` also needs cargo and jq. The `ubuntu-latest` image had all of them on 2026-12-03.

## 1. Copy five things

From this repository into yours:

| Copy | To |
|---|---|
| the block in `contract/CONTRACT.md` | append to the root `AGENTS.md`. Claude Code users also add a root `CLAUDE.md` containing the line `@AGENTS.md`. |
| `packs/rust/cleanroom-gate.yml` | `.github/workflows/cleanroom-gate.yml` |
| `gates/fetch-pr.sh`, `gates/diff-scan.sh`, `gates/gap-gate.sh`, `gates/policy.txt`, `packs/rust/lock-delta.sh`, `packs/rust/prepare-tree.sh`, `packs/rust/workspace-check.sh` | `.github/cleanroom/` |
| `packs/rust/deny.toml` | `deny.toml` at the repository root |
| `packs/rust/CODEOWNERS.example` | `.github/CODEOWNERS`, with `@owner` replaced by your code owners |

The `CLAUDE.md` line: this repository has such a `CLAUDE.md`, and a Claude Code session working in it on
2026-12-03 received the `AGENTS.md` contract through that line. Other agents and other versions were not
checked.

Optional: `templates/specs/GAPS.md` as `specs/GAPS.md`, and `templates/pull_request_template.md` as
`.github/pull_request_template.md`.

Then:

- Keep LF line endings in the scripts. Add this line to `.gitattributes` and commit it with the scripts:

  ```
  .github/cleanroom/*.sh text eol=lf
  ```

  Check with `git ls-files --eol .github/cleanroom/`: every script must show `i/lf`. A script stored with
  CRLF line endings does not run on the Linux runner, and the gate then fails every pull request.
- Make the scripts executable in git: `git update-index --chmod=+x .github/cleanroom/*.sh` (needed when
  you commit from Windows).
- Edit `.github/cleanroom/policy.txt`: the copyright holders and SPDX ids your own files use, and your own
  license files. The file explains its keys. `exempt` lines are the escape hatch for a file the gate must
  not scan (for example a binary file, which the diff gate cannot read); `allow-symlink` and
  `allow-gitlink` lines let the dependency job accept a symlink or submodule. Each one is a
  code-owner-reviewed change.
- Edit the license allowlist in `deny.toml` if your project needs a different one.

There is no sync tool. To update, copy the files again and review the diff. To test a copy, run
`tests/gates.sh <path to your .github/cleanroom>` from a checkout of this repository (bash and git; the
workspace cases also need cargo and jq).

## 2. Bootstrap order

`pull_request_target` runs the workflow from the default branch, so the workflow, the scripts,
`.gitattributes`, `deny.toml` and `CODEOWNERS` go to `main` in one commit **before** the ruleset is
switched on. The first pull request after that exercises them. Until the workflow is on `main`, pull
requests run no gate.

That first commit must not contain a `GAP-<nn>` marker outside `specs/` or an open entry in
`specs/GAPS.md`. The gap gate reads the whole tree of every pull request, not only its diff, so a marker
already on `main` fails every pull request until a pull request removes it.

## 3. Repository settings checklist

Ruleset on `main` (Settings, Rules, Rulesets):

- [ ] Enforcement status: active. Bypass list: empty.
- [ ] Require a pull request before merging, with:
  - [ ] Require review from Code Owners;
  - [ ] Require approval of the most recent reviewable push;
  - [ ] Dismiss stale pull request approvals when new commits are pushed.
- [ ] Require status checks to pass: `cleanroom-diff` and `cleanroom-deps`, each with **GitHub Actions**
  selected as the expected source. The job names are unique on purpose: GitHub documents that the same job
  name in several workflows gives ambiguous results.
- [ ] Under the status check rule: require branches to be up to date before merging. Both jobs check the
  event's base and head commits. With this on, a pull request merges only when its head contains the
  current `main`, so with squash merging the tree the jobs checked is the tree that lands. Without it, a
  pull request checked against an older `main` can merge after `main` has moved.
- [ ] Block force pushes.
- [ ] Optional, under the pull request rule: allowed merge methods, squash only. In the 2026-12-03 run a
  ruleset with only squash allowed refused merge-commit and rebase merges while the repository setting
  still allowed them.

General settings:

- [ ] Pull requests: allow squash merging only. The diff gate reads the net change of a pull request. With
  merge commits or rebase merging, content added and later removed inside the pull request would still
  enter history.

The code-owner items only protect anything when the agent pushes as an identity that is not a code owner
(section 4). **On the cleanroom-ai repository itself they are off** until that identity exists; its
current settings are listed in [`LIMITS.md`](../LIMITS.md#this-repositorys-settings).

## 4. Agent identity

The agent pushes as a separate bot account that is a member of the organisation with write access, is not
a code owner and is not an admin. Its token has Contents and Pull requests write, and neither Workflows nor
Administration.

A fine-grained token made under the maintainer's own account is not a separate identity: GitHub ties it to
that user, and a pull request's author cannot approve it. When the agent pushes under the only code
owner's account, nobody can give that pull request a valid code-owner approval, so the code-owner rule
cannot hold the agent's changes to the gate.

What was observed: in the 2026-12-03 run, with "Require review from Code Owners" on and **zero**
required approvals, GitHub did not request a code-owner review on pull requests whose author was the
only code owner, and they stayed mergeable while changing owned files. That run cannot tell whether the
cause was the author being the owner or the zero-approval setting. The recommended settings above have
not yet been tested with a pull request from a non-owner identity. Do not count on the code-owner rule
until that test has been done.

## 5. Credentials and private repositories

- The workflow grants `contents: read` and passes no secret other than the job token.
- `cleanroom-diff` checks out the base commit with the default `actions/checkout` credential and runs
  nothing from the pull request.
- `cleanroom-deps` checks out the base commit with `persist-credentials: false`, so the checkout leaves no
  credential in the git configuration. The job token is given, through git's environment configuration,
  to the one command that fetches the pull request head. Whether the runner holds any other credential on
  disk was not checked.
- Neither job checks out the pull request with `actions/checkout`: both check out the base commit and
  fetch the pull request head as git objects.
- Branch protection, rulesets and code-owner enforcement depend on the GitHub plan. On the GitHub Free
  plan, GitHub refused both a ruleset and branch protection for a private repository ("Upgrade to GitHub
  Pro or make this repository public to enable this feature", 2026-12-03), and its pricing page lists
  repository rules and code owners for public repositories only on Free. There the workflow still runs
  and reports, but nothing stops a merge with failing checks: the gate is advisory and this project makes
  no claim.

## 6. Reading a failure

- Both jobs start with `fetch-pr.sh`. It fails when the checked-out commit is not the event's base commit,
  or when the pull request head is no longer the event's head commit (a newer push has its own run).
- `cleanroom-diff` prints the merge base, the files the pull request changes, and one `finding:` line per
  problem, with an annotation on the file and line. The rule name is in brackets: `spdx`, `copyright`,
  `license-text`, `encoding`, `patch`, `vendored-path`, `cargo-layout`. File names and excerpts are printed
  with control characters and backslashes as `\xNN`. A git error stops the scan with exit status 2.
- `gap-gate` prints one `finding:` line per marker or bad entry. `specs/GAPS.md` must be a regular UTF-8
  file in the format of `templates/specs/GAPS.md`; anything else in its entry list fails.
- `lock-delta` writes a table of `Cargo.lock` changes to the job summary. It reports and does not judge
  the changes, but a git or script error (for example, no merge base) fails the job.
- `cleanroom-deps` prints what `prepare-tree.sh` rejected (symlinks and gitlinks not allowed in
  `policy.txt`) or removed from the pull request tree, then the result of `workspace-check.sh` (every
  `Cargo.toml` in the tree must be the root manifest or a workspace member, per `cargo metadata`), then
  the cargo-deny report.
