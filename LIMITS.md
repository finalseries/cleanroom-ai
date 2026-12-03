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
| Diff gate (`diff-scan.sh`) | In every file the pull request adds or changes, read whole at the head: each SPDX license tag's value is exactly one of the expressions `policy.txt` lists (after removing blanks and at most one `*/`, `-->` or backtick at the end, or, inside a Markdown inline code span, up to the closing backtick; nothing is parsed); in each copyright notice of the forms listed under [Copyright notices the diff gate reads](#which-copyright-notices-the-diff-gate-reads), a holder `policy.txt` allows; none of the license-text phrases it looks for outside the license files `policy.txt` names; the file is UTF-8 text. No new file under `vendor/`, `third_party/` and similar directories. No `Cargo.lock` outside the cargo root, and no `Cargo.toml` outside it or that is not a regular file (by path and mode only). A git error fails the job. | Code copied without such marks. Copyright notices in other forms. License text that is paraphrased, reformatted or wrapped differently from the phrases it looks for. Files the pull request does not change. Anything in a file `policy.txt` exempts. |
| Gap gate (`gap-gate.sh`) | The pull request's tree holds no `GAP-<nn>` marker outside `specs/`, searched as bytes (text in another encoding is not decoded). `specs/GAPS.md`, when present, is a regular UTF-8 file in the template's format with no open entry, and each resolved entry names a requirement id that occurs in `specs/`. A git read error, including one during the marker search, fails the job. | That the answer in `specs/` is right. The reviewer reads the `GAPS.md` diff. |
| Dependency gate (`cleanroom-deps`) | The pull request's tree has no symlink or gitlink that `policy.txt` does not allow. With its `.cargo/`, `rust-toolchain*` and `deny.toml` removed, `cargo metadata` (the same pinned toolchain as cargo-deny) shows every `Cargo.toml` in it is the root manifest or a member of the checked workspace, and no member or direct `path` dependency of a member lies outside the tree; that workspace's dependency graph, resolved with the base commit's `deny.toml`, passes cargo-deny's `licenses`, `sources` and `bans` checks. | Security advisories (left out of the required gate). Whether a crate's declared license is accurate. What cargo reads from the network or from the base checkout while it resolves: `workspace-check.sh` does not resolve the full graph (`--no-deps`) and does not read `[patch]` overrides, and cargo-deny, which does, runs in a container that also sees the base checkout in the job directory. |
| Lock delta (`lock-delta.sh`) | Nothing; it reports, for the reviewer, the crates whose name, version or source changed in `Cargo.lock`. A lockfile it cannot read (git error, not a regular file, not UTF-8, a `[[package]]` entry without `name` or `version`, or a line whose first word is `name`, `version` or `source` that is not in cargo's `key = "value"` form) fails the job; no lockfile counts as no crates. | That every lockfile change is listed: checksums, dependency lists and everything outside those three lines are not compared or validated as TOML. |
| Code-owner review and the ruleset | Only when the ruleset requires code-owner review and the agent pushes as an identity that is not a code owner: a human code owner approved changes to the gate, its policy, `specs/`, manifests and tool configuration. With "up to date" required: nothing reached `main` without both checks passing on a head that contained the current `main`, as far as GitHub counts only the real jobs for the two required checks (one case is not tested; see [Known Limitations](#known-limitations)). | That an approval from someone who is not a code owner leaves the pull request blocked; with two accounts this was not tested (see [Known Limitations](#known-limitations)). Anything, if the repository's plan does not enforce rulesets. See `docs/INSTALL.md`. |
| Isolation Recipes (`docs/ISOLATION.md`) | Which sources the implementing model could reach during a session, as far as the recipe was followed. | What the model actually read; no tool here records it. The model's training data. A recipe nobody followed. |

## Which copyright notices the diff gate reads

The diff gate reads a line as a copyright notice in exactly these three cases, and nothing else:

1. `SPDX-FileCopyrightText` or `SPDX-SnippetCopyrightText`, then optional blanks and a colon, anywhere on
   the line, in any letter case.
2. At the start of the line, after blanks, comment markers (any run of `/ * # ; % !` and backticks, two
   or more `-`, `<!--`, `{#`, `{-`, `(*`) and HTML start tags such as `<footer>`: the word `Copyright` or `COPYRIGHT`
   (an `s` may follow) and then a blank, a colon, `(c)`, `©` or a digit; or the sign `©`. Not applied in
   the license files `policy.txt` names, whose text uses the word in sentences.
3. Anywhere on the line, in any letter case: `copyright` followed by `(c)`, `©` or a digit; `©` followed by
   a digit; `(c)` followed by a four-digit year.

No year is needed in cases 1 and 2. A notice inside a Markdown inline code span (an odd number of
backticks before it on its line) ends at the closing backtick. The holder is the rest of the notice
without the marker, `(c)`, `©`,
four-digit years and the separators `- , : ;` at its front, and without comment closers, backticks, HTML
end tags such as `</footer>`, "All rights reserved" and a final `.`, `,` or `;` at its end. It must equal a
`copyright` line of `policy.txt` exactly (a run of blanks counts as one blank).

Not read as a notice: any other form, for example a notice that begins mid-line without a year
(`see Copyright Example Corp`, also inside a code span in the middle of a sentence), `(C) Example Corp`
without a year, a line that starts with `copyright` in
lower case and has no year, or the second line of a notice wrapped over two lines. REUSE's structured
files are not understood: `REUSE.toml`, whose `key = "value"` fields match none of the forms, `.license`
companion files and DEP-5 files (`.reuse/dep5`) are scanned as ordinary text when a pull request changes
them, and nothing ties them to the files they describe. A project that records copyright and licensing
only in such files gets no holder or license check from this gate.

Ordinary text that still fails: a line that starts with `Copyright` and a word is read as a notice with
that word as the holder, for example a heading `## Copyright and license` or a line
that reads `Copyright law differs by country.` on its own. An SPDX tag shown inside an HTML element or a double-backtick code span keeps
the end tag or the backticks in its value and fails. The way out for such a file is an `exempt <path>`
line in `policy.txt`, which a code owner adds; the gate then skips that file entirely.

Inside a Markdown inline code span, an SPDX value or a copyright notice ends at the closing backtick and
the rest of the line is not read. A source line that shows an allowed tag or holder in backticks and
names another license or holder after the closing backtick therefore passes.

## Known Limitations

v0.1 is a preview. Each item says what is not checked and what that means for a repository that adopts the
gate.

- **Code-owner approval is required here, but only two accounts tested it.** The ruleset requires one
  approval, code-owner review and approval of the most recent push, and the agent pushes as a bot account
  with write access that is not a code owner. Its pull requests that added `.cargo/config.toml` or changed
  a `Cargo.toml` below the root passed both checks and stayed blocked; the bot could neither approve nor
  merge them (see [Code-owner hold](#code-owner-hold-checked-on-2026-12-03)). Not shown: that an approval
  from someone with write access who is not a code owner leaves such a pull request blocked, because the
  repository has no third account; and the owner approving and merging a bot pull request, which is to
  happen first on the pull request that adds this section. An adopter has to run the same test with their
  own agent identity (`docs/INSTALL.md`, sections 3 and 4).
- **Only the copyright notice forms above are read.** A notice in any other form, or recorded only in
  `REUSE.toml`, `.license` or DEP-5 files, is not checked against `policy.txt`.
- **Some ordinary documents fail the diff gate.** Headings or sentences that start with `Copyright` and an
  SPDX tag inside HTML or a double-backtick span fail (see above); a code owner exempts such a file.
- **The UTF-8 check does not enforce the Unicode upper limit.** `diff-scan.sh`, `gap-gate.sh` and
  `lock-delta.sh` accept byte sequences for code points above U+10FFFF as UTF-8 (as glibc's `iconv`
  does). Such a file is scanned as text instead of failing as unreadable, and a strict decoder may read
  it differently from the gate.
- **`git diff --raw` records are checked for shape, not consistency.** `diff-scan.sh` checks each record's
  modes, object ids and status letter, but not that they agree with the status (a deletion's new side,
  for example) or that the path is non-empty. Git writes consistent records; a git that exits 0 with an
  inconsistent one could make the gate skip a file.
- **Git LFS files are scanned as their pointers.** Both gates read the pointer stored in git, not the file
  in LFS storage, so a file added through LFS passes whatever it contains. Keep source and documentation
  out of LFS, or review LFS files by hand.
- **Some test names claim more than their checks.** In `tests/gates.sh`, for example, "unchanged files are
  not read" shows only that an unchanged file gives no finding, the exempt case triggers two rules, not
  every rule, the shallow-fetch case does not show that ancestry was skipped, the workflow-order case reads
  script names from the YAML text rather than from each job's steps, and the shared assertion counts
  annotations instead of matching each one to its finding. A passing case shows what its checks assert,
  not everything its name says.
- **The two cargo steps do not share one path boundary.** `workspace-check.sh` sees members and their
  direct `path` dependencies but neither the resolved graph nor `[patch]` overrides; cargo-deny resolves
  those in a container that also sees the base checkout. An override that points outside the pull
  request tree is resolved from whatever is there, without the workspace check.
- **An impostor check is not tested for the case where the real job never runs.** A same-named job in
  another workflow did not satisfy the required check while the real job ran and failed. Whether it would
  when the real job is never created was not tested; keep the job names unique and `.github/` owned.
- **The gap gate searches for markers as bytes.** A `GAP-<nn>` marker in UTF-16 or another encoding that
  is not ASCII-compatible is not found.
- **The cargo-deny archive is not checked against a hash.** The pinned action downloads a fixed cargo-deny
  version without a checksum (see below), so the binary that runs depends on the release host at run time.
- **The lock delta reads three line types.** The table compares only `name`, `version` and `source`;
  checksum and dependency-list changes do not appear in it, and the file is not validated as TOML there
  (cargo still parses it in `cleanroom-deps`).

## A PR the checks pass may still need review

The gate does not reject a pull request that changes `.cargo/`, `rust-toolchain*`, `deny.toml`, the workflow
or the gate scripts. It runs the base commit's copies and ignores the pull request's. The change itself is
held by code-owner review. Without required code-owner review, such a change can merge with green checks and
take effect on the next pull request. This repository requires code-owner review; see below.

## This repository's settings

Read back from the GitHub API on 2026-12-03, before the code-owner hold test below:

- Ruleset "cleanroom main" on `refs/heads/main`: active, empty bypass list.
- Pull request required, with 1 required approval, code-owner review on, approval of the most recent push
  on, stale approvals dismissed on push, squash the only allowed merge method. The API also reports
  `require_extra_approval_for_unattributed_changes: true`; what that setting holds was not tested.
- Required checks `cleanroom-diff` and `cleanroom-deps`, source GitHub Actions; branches must be up to
  date before merging.
- Force pushes blocked. Repository setting: squash merging only.
- Actions event policy "cleanroom gate: allow pull_request_target" (added 2026-12-03; before that the
  repository had no Actions policy): active, workflow path `.github/workflows/cleanroom-gate.yml` only,
  allowed events `pull_request_target` only.

The agent pushes as a separate bot account: an organisation member with write access, not a code owner
and not an admin. Its fine-grained token is limited to this repository, with Contents and Pull requests
read and write; that it lacks the Workflows permission shows in the last test below. The only code owner
is the repository admin.

## Code-owner hold, checked on 2026-12-03

With the settings above, using the bot account's token. Each pull request was closed unmerged.

| Test | Result (from the API) |
|---|---|
| [#38](https://github.com/finalseries/cleanroom-ai/pull/38): the bot adds `.cargo/config.toml` | `cleanroom-diff` and `cleanroom-deps` passed; `reviewDecision` `REVIEW_REQUIRED`, `mergeStateStatus` `BLOCKED`; a review was requested from the code owner as code owner |
| [#39](https://github.com/finalseries/cleanroom-ai/pull/39): the bot changes `packs/rust/fixture/crates/x/Cargo.toml` | the same |
| The bot approves #38 | refused (422): "Can not approve your own pull request" |
| The bot squash-merges #38 through the API, while it read `BLOCKED` | refused (405): "Repository rule violations found. Waiting on code owner review from yohaneowo." |
| The bot pushes a branch whose only change is to `.github/workflows/gate-tests.yml` | refused: "refusing to allow a Personal Access Token to create or update workflow `.github/workflows/gate-tests.yml` without `workflow` scope" |

The last test was first run while the token still had the Workflows permission; the push was then
accepted, and the branch was deleted without a run starting. The token's settings decide this, not the
ruleset.

Not shown: that an approval from someone with write access who is not a code owner leaves such a pull
request blocked (the repository has only the code owner and the bot account), and the code owner approving
and merging a bot pull request, which is to happen first on the pull request that adds this section.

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
  a pull request from a non-owner is held, were not tested then, because no second account existed. With
  one required approval, see [Code-owner hold](#code-owner-hold-checked-on-2026-12-03).

## Fixes in #15, checked on 2026-12-03

[`tests/gates.sh`](tests/gates.sh) builds throwaway git repositories and runs the gate scripts against them;
the `gate-tests` workflow runs it on pull requests into `main` for which GitHub runs the `pull_request`
event (GitHub does not run it while a pull request has a merge conflict); it is not a required check. On
Ubuntu it passed all 38 cases with the current scripts. Run against the scripts as they were before these
fixes, 37 cases ran (the check of this repository's own copies runs only on them): 24 failed, every case
the fixes target, and the 13 that check unchanged behaviour passed. The summary line said "25 failed"
because it counted two failed assertions of one case separately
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

## Fixes in #23, checked on 2026-12-03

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

## Fixes in #32, checked on 2026-12-03

The diff gate reads copyright notices in the forms listed above, including `SPDX-SnippetCopyrightText`
and notices without a year, and lets an allowed value or holder through in a Markdown code span followed
by punctuation or more text and in an HTML footer. `git merge-base` failing is a tool error (exit status
2), apart from "no merge base" (exit status 1). The gap gate treats an object `git grep` cannot read as a
read error; before, `git grep` exited 1 for it, as for "no match". `lock-delta.sh` rejects a `source` line
that is not in `key = "value"` form instead of ignoring it
([#32](https://github.com/finalseries/cleanroom-ai/pull/32)).

`tests/gates.sh` passed all 62 cases on Ubuntu. Against the scripts as they were before #32, 60 cases ran:
6 failed, every case those changes target, and 54 passed
([#36](https://github.com/finalseries/cleanroom-ai/pull/36)). A follow-up applies the code-span boundary
to copyright notices as well and replaces the new diff cases with pairs: each notice form and each place
where ordinary text is let through is run with an allowed holder or value, which must pass, and with a
foreign one in exactly the same place, which must fail. Against #32's scripts these pairs found a notice
without a year in a code span at the start of a line that was not read, and an allowed holder in a code
span mid-sentence that failed.

Pull requests opened against the gate on GitHub, each closed unmerged:

| Pull request | Change | Result (job log) |
|---|---|---|
| [#33](https://github.com/finalseries/cleanroom-ai/pull/33) | `SPDX-SnippetCopyrightText` tag with a holder off the policy | `cleanroom-diff` failed: `[copyright]` "copyright holder not allowed by policy.txt: Example Upstream" |
| [#34](https://github.com/finalseries/cleanroom-ai/pull/34) | copyright line without a year, holder off the policy | `cleanroom-diff` failed: `[copyright]`, same message |
| [#35](https://github.com/finalseries/cleanroom-ai/pull/35) | Markdown sentence that shows an allowed SPDX tag in inline code, mid-sentence | both checks passed |

What stayed open is listed under [Known Limitations](#known-limitations).
