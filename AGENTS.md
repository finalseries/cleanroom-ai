<!-- cleanroom-ai contract v2. A working agreement. Not legal advice. -->
## Provenance contract
- Build from `specs/`, this repository and dependencies already in the lockfile.
- Reference implementations and their tests are not inputs. Never open, fetch or ask for them.
- Reject outside code, comments and tests even when pasted into chat. Implement from `specs/`.
- Protected CI rejects disallowed licenses, foreign copyright or SPDX notices in changed files and open GAP markers.
- Add or upgrade a dependency only when required. Run `cargo deny check licenses sources bans` first. Stop the addition on failure.
- Declare `Profile: Lite` or `Profile: Strict` in the PR description and list every lockfile change.
- List each changed sealed path in the PR as routine or a hard red line. Routine changes may proceed.
  For hard red lines, stop and ask a human before adding an external dependency or OS flag, changing existing behaviour or a persisted format,
  deleting or weakening a test, or touching data deletion, elevation, system hooks, networking, cryptography or signing.
- If `specs/` leaves required behaviour unclear, never guess or rely on memory. Append only a `## GAP-<nn>` entry to `specs/GAPS.md`
  with `Status: open` and one `Question:` line. Omit original internals. Put `todo!("GAP-<nn>")` there in code and continue unaffected work.
- Leave `.github/`, `.cargo/`, `deny.toml`, `rust-toolchain*`, `specs/` (except `GAPS.md`) and this block to a human code owner.
- End each task with open GAP IDs, dependency changes and changed sealed paths. Report "none" for each empty list.
