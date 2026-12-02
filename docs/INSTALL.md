# Installing the Rust pack

Engineering workflow. **Not legal advice.** Read [`LIMITS.md`](../LIMITS.md) first: the gate vouches for
less than its name suggests.

## Before you start

- The repository's default branch is `main`. The workflow triggers on `pull_request_target` for pull
  requests into `main`, and `pull_request_target` runs the workflow from the default branch. If your
  default branch has another name, change `branches: [main]` in the workflow.
- The Cargo workspace root is the repository root. If it is not, set `CLEANROOM_CARGO_ROOT` in the
  workflow to the directory that holds the root `Cargo.toml` (this repository does that for its fixture
  in `packs/rust/fixture/`). Every `Cargo.toml` must then live under that directory.
- The runner is `ubuntu-latest`. The scripts need bash, git and a POSIX awk.

## 1. Copy five things

From this repository into yours:

| Copy | To |
|---|---|
| the block in `contract/CONTRACT.md` | append to the root `AGENTS.md`. Claude Code users also add a root `CLAUDE.md` containing the line `@AGENTS.md`. |
| `packs/rust/cleanroom-gate.yml` | `.github/workflows/cleanroom-gate.yml` |
| `gates/diff-scan.sh`, `gates/gap-gate.sh`, `gates/policy.txt`, `packs/rust/lock-delta.sh`, `packs/rust/prepare-tree.sh` | `.github/cleanroom/` |
| `packs/rust/deny.toml` | `deny.toml` at the repository root |
| `packs/rust/CODEOWNERS.example` | `.github/CODEOWNERS`, with `@owner` replaced by your code owners |

Optional: `templates/specs/GAPS.md` as `specs/GAPS.md`, and `templates/pull_request_template.md` as
`.github/pull_request_template.md`.

Then:

- Make the scripts executable in git: `git update-index --chmod=+x .github/cleanroom/*.sh` (needed when
  you commit from Windows).
- Edit `.github/cleanroom/policy.txt`: the copyright holders and SPDX ids your own files use, and your own
  license files. The file explains its four keys. `exempt` lines are the escape hatch for a file the
  gate must not scan; each one is a code-owner-reviewed change.
- Edit the license allowlist in `deny.toml` if your project needs a different one.

There is no sync tool. To update, copy the files again and review the diff.

## 2. Bootstrap order

`pull_request_target` runs the workflow from the default branch, so the workflow, the scripts,
`deny.toml` and `CODEOWNERS` go to `main` in one commit **before** the ruleset is switched on. The first
pull request after that exercises them. Until the workflow is on `main`, pull requests run no gate.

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
- [ ] Block force pushes.
- [ ] Optional, under the pull request rule: allowed merge methods, squash only. In the 2026-12-03 run a
  ruleset with only squash allowed refused merge-commit and rebase merges while the repository setting
  still allowed them.

General settings:

- [ ] Pull requests: allow squash merging only. The diff gate reads the net change of a pull request. With
  merge commits or rebase merging, content added and later removed inside the pull request would still
  enter history.

## 4. Agent identity

The agent pushes as a separate bot account that is a member of the organisation with write access, is not
a code owner and is not an admin. Its token has Contents and Pull requests write, and neither Workflows nor
Administration.

A fine-grained token made under the maintainer's own account is not a separate identity: GitHub ties it to
that user, and pull request authors cannot approve their own pull requests. A solo maintainer whose agent
pushes under the maintainer's account can never satisfy the code-owner rule, and turning the rule off
removes the only thing that holds changes to the gate itself.

In the 2026-12-03 run, with "Require review from Code Owners" on and zero required approvals, GitHub did
not ask for a code-owner review on pull requests whose author was the only code owner: they stayed
mergeable while changing owned files. Do not count on the code-owner rule until a non-owner identity
opens the pull requests.

## 5. Private repositories

- `cleanroom-deps` checks out the base branch with `persist-credentials: false`, so no credential is on
  disk while cargo reads the pull request tree. A plain `git fetch` then has no credential on a private
  repository, so the job passes the job token to that one fetch command only. `cleanroom-diff` keeps the
  default credential because it runs nothing from the pull request.
- `actions/checkout` v7 refuses to check out fork pull request code under `pull_request_target` unless
  `allow-unsafe-pr-checkout` is set. This workflow never checks out the pull request with that action.
- Branch protection, rulesets and code-owner enforcement depend on the GitHub plan. On the GitHub Free
  plan, GitHub refused both a ruleset and branch protection for a private repository ("Upgrade to GitHub
  Pro or make this repository public to enable this feature", 2026-12-03), and its pricing page lists
  repository rules and code owners for public repositories only on Free. There the workflow still runs
  and reports, but nothing stops a merge with failing checks: the gate is advisory and this project makes
  no claim. The squash-only repository setting still applies on Free.

## 6. Reading a failure

- `cleanroom-diff` prints the merge base, the files the pull request changes, and one `finding:` line per
  problem, with an annotation on the file and line. The rule name is in brackets: `spdx`, `copyright`,
  `license-text`, `vendored-path`, `cargo-layout`.
- `gap-gate` prints one `finding:` line per marker or bad entry.
- `lock-delta` writes a table of `Cargo.lock` changes to the job summary. It never fails the job.
- `cleanroom-deps` prints what `prepare-tree.sh` removed from the pull request tree, then the cargo-deny
  report.
