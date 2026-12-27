# Limits

## The memorisation statement

No layer here can detect whether a model reproduced code memorised in training
or a person supplied a reference algorithm in a prompt. Unmarked copying can
pass every gate. Isolation limits access during a session. It cannot recover
what the model learned earlier or record what the session actually read.
This is an engineering workflow. **Not legal advice.**

## What each layer vouches for

| Layer | What it checks | What remains outside the check |
|---|---|---|
| [Contract](contract/CONTRACT.md) and [isolation](docs/ISOLATION.md) | The contract sets expectations. OS and physical boundaries restrict access where deployed. | Agent compliance, independent authorship and actual inputs. |
| Event binding | Each job runs the workflow commit's scripts and policy, fetches the exact event head and checks its identity. Diff also requires that head to contain the workflow commit. | A later advance of the target branch. Require up-to-date branches. |
| File scan | Whole added or modified files must be UTF-8 text without NUL, with exact allowed SPDX expressions and recognised holders. Checks include known license phrases outside named licenses, new vendored paths and Cargo layout across the head. | Unchanged content, exempt paths, reworded license text and unrecognised notices. |
| PR declarations | From merge base to head, each changed sealed path must appear in the body. A strict path requires `Profile: Strict`. Deletions, both names of renames and exempt paths count. | Whether the classification is right, a human approved a hard red line or the profile's tests ran. |
| Gap gate | Searches the head tree outside `specs/` for markers. If present, `specs/GAPS.md` must be a regular UTF-8 file in the template format. Each entry must be resolved with a requirement ID found in the specs. | Correctness of the cited answer. |
| Dependency gate | Rejects unapproved symlinks and gitlinks. Removes PR Cargo, toolchain and deny configuration. Checks workspace membership, direct path boundaries and cargo-deny licenses, sources and bans under base policy. | Security advisories, truthful license metadata and all transitive path resolution. |
| Lock delta | Reports changes in package name, version and source. Missing lockfiles count as empty. Read errors, non-regular files and malformed tracked fields fail the job. | Checksums, dependency lists and full TOML validation. |
| Redline guard, [opt-in](docs/AUTO_MERGE.md) | Changed paths, added lines and falling test counts against base rules. Passes a hit only when, in the PR's reviews read from the GitHub API, a listed approver's latest approval, request for changes or dismissal is an approval of that head commit. | Changes no pattern describes, whether the independent review took place and who was behind the approver's account. |
| Ruleset and CODEOWNERS | With enforcement and separate identities, owned changes need human review and both required checks must pass on an up-to-date branch. | An owner's own token cannot establish that separation. Green checks use the existing policy even when the PR changes it. |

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
line in `policy.txt`, which a code owner adds; content and layout checks then skip the file. Declaration rules still apply.

Inside a Markdown inline code span, an SPDX value or a copyright notice ends at the closing backtick and
the rest of the line is not read. A source line that shows an allowed tag or holder in backticks and
names another license or holder after the closing backtick therefore passes.

## Known Limitations

- **Check selection.** GitHub evaluates the [latest check suite for each workflow](https://docs.github.com/en/pull-requests/how-tos/merge-and-close-pull-requests/troubleshooting-required-status-checks)
  on the relevant commit. An older run can remain visible in the API. A job skipped
  by a condition counts as successful. GitHub warns that [duplicate names across workflows](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches)
  are ambiguous and can block merging. There is no documented global newest-run
  tie-breaker across workflows. Keep each job name unique and protect workflow files.
  Only `cleanroom-diff.yml` subscribes to [edited events](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#pull_request_target).
  Its concurrency group is separate, so edits neither create nor cancel a dependency job.
- **Body snapshots.** A run reads the event's PR description. Re-running an old
  event can check stale text. Path and profile matches are literal substrings,
  including examples, comments or longer names. A matching Strict declaration
  takes precedence if both profiles appear. CI does not require Lite on other paths.
- **Text and paths.** Only the notice forms above are recognised. The SPDX check
  strips surrounding blanks and one trailing `*/`, `-->` or backtick before exact
  comparison. glibc iconv can accept values beyond U+10FFFF. Gap markers are
  searched as bytes and may be missed in UTF-16. LFS pointers alone are scanned.
  Raw diff records are checked for shape and rely on git for consistency.
- **Workspace boundary.** Offline metadata uses `--no-deps`. It cannot verify
  the full graph or `[patch]` overrides. The cargo-deny container also sees the
  base checkout, so paths outside the PR tree can resolve there.
- **Redline guard.** Patterns recognise names and text. Aliased calls, a wrapper around
  an existing network function, a weaker expected value and most persisted format changes
  pass. The independent reviewer has to catch them. An `added-code` rule tells Rust test code
  by its path and layout and does not parse it. Shipped code laid out as a test module, or a file
  under `tests/` that shipped code includes, passes that rule. Text inside NUL bytes or other encodings
  is left to `cleanroom-diff`. An approval does not start a run: a human reruns the failed
  job, and only then does the guard read the reviews. A dismissal before the rerun blocks
  again; a merge that auto-merge already made stands.
  `keep-total` counts lines, so a new trivial test makes up for a deleted one. `lock` does not see
  third-party code copied into the repository, or a new version of a known package. A `release`
  line stops nothing: it is only as good as the review before the release.
- **Enforcement.** Without required checks, code-owner review and a separate
  agent identity, the gates are advisory. Review the actual [repository settings](docs/INSTALL.md#protect-the-default-branch)
  and check that workflow changes cannot arrive through an agent's token.

## This repository's settings

The GitHub API reported these settings on 2026-12-19 before the v2 installation.

- Active `cleanroom main` ruleset on `main`, empty bypass list, force pushes
  blocked and squash only. One approval, code-owner review and approval of the
  latest reviewable push are required. New pushes dismiss stale approvals.
- Both `cleanroom-diff` and `cleanroom-deps` are required from GitHub Actions
  with up-to-date branches. This repository checks `packs/rust/fixture`.
- The active Actions policy allowed `pull_request_target` for
  `.github/workflows/cleanroom-gate.yml` alone. A v2 installation also needs
  `.github/workflows/cleanroom-diff.yml`. Neither path declaration rule is
  enabled in the distributed policy.

## What the pinned actions fetch

The workflows pin checkout and cargo-deny-action by full commit SHA.
The cargo-deny Docker action pins its Rust image by digest and downloads a
fixed cargo-deny release at run time without verifying a checksum. The release
host still determines those bytes.
