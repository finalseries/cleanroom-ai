# B side · Implement from the spec

Start in the [isolated environment](ISOLATION.md). Use the [contract](../contract/CONTRACT.md)
and the reviewed `specs/` in this repository. Keep reference implementations, tests, pasted
snippets and A-side chat history out of the workspace and the model's context.

## Choose the profile

Read `.github/cleanroom/policy.txt` from the target branch. Compare the merge base to
your head with `git diff --no-renames --name-only origin/main...HEAD`. Include deletions
and both names of a rename. Recheck the profile when the diff changes.

| Paths in the PR | Declare in the PR body | Review and testing |
|---|---|---|
| No `strict` match | `Profile: Lite` | Sketch the change in at most half a page. Have one independent reviewer read the diff. Run unit tests on the primary toolchain. Skip mutation tests and live machine probes. |
| Any `strict` match | `Profile: Strict` | Model all states, transitions, failures and recovery. Have multiple models review independently in isolation. Verify on clean copies with two toolchains and run mutation tests. |

Ask maintainers to mark system hooks, cross-process or elevated operations, persistence
that protects against data loss, and installer or updater signing as Strict.
CI checks the declaration on matching paths. Reviewers verify the work behind it.

## Check sealed files before editing

A `sealed` match requires a separate line in the [PR description](../templates/pull_request_template.md)
for each affected file. Give the repository-relative path, category and what changed.
Sealing and Strict are independent. A hard red line takes priority over routine work.

| Category | Action | Changes |
|---|---|---|
| Routine | Proceed and list for spot checks | Add a read-only function or submodule, connect UI components or adjust styling without changing execution order, add tests, or update routine test constants for a new page while preserving core assertions. |
| Hard red line | Stop and ask a human before proceeding | Add an external dependency or OS flag, change existing behaviour or a persisted format, delete or weaken a test, or touch data deletion, elevation, system hooks, networking, cryptography or signing. |

For example, list `src/view.rs — routine, added a read-only page count`.
Include the human decision for any hard red line. Files reserved for a human code owner
in the contract stay reserved even for routine changes. CI checks path mentions only.

## When the spec is silent

Append an open question to [the gap log](../templates/specs/GAPS.md) in `specs/GAPS.md`.
Mark the blocked spot as the contract directs and continue independent work. Once the
[A side answers](A_SIDE.md#answering-gaps), implement the cited requirement and remove
the marker. Open entries and markers outside `specs/` block the PR.

## When to run tests

- **Every PR** — run the headless suite and every new test in the PR. Record added tests and results.
- **Before merge or at batch close** — run the full, slower regression suite. Apply the chosen profile's additional checks.
- **At module completion or before release** — desktop projects use the [Windows smoke checklist](../packs/windows-desktop/SMOKE.md) for real hardware and OS interactions. See [desktop testing](../packs/windows-desktop/DESKTOP_TESTING.md).

## Who merges

A human merges every pull request by default, and every Strict pull request always.
A maintainer may enable [Lite conditional auto-merge](AUTO_MERGE.md) before work starts.
The agent then follows the [block added to `AGENTS.md`](../contract/AUTO_MERGE.md).

Both profiles require `cleanroom-diff` and `cleanroom-deps`. For failures, see
[installation and diagnostics](INSTALL.md#read-a-failure).
