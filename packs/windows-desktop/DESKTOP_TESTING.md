# Windows desktop testing

Run headless tests and the PR's new tests on each change. Make isolation the
test harness default. Give each test its own settings and temporary data, use
deterministic input, and isolate the active input method, focus and keyboard
layout. Restore any desktop state the harness changes, even after a failure.

Put bounded retries for busy shared resources such as the clipboard in the
harness. Retry acquisition only. Report the last error and elapsed time on
timeout. Keep assertion failures visible. Daily checks need no exclusive lock
on the desktop.

Run the full interactive desktop regression suite before merge or when a batch
closes. Give cases that require focus a dedicated session. At module completion
or before release, reserve [10–15 minutes on real hardware](SMOKE.md) for the
remaining OS interactions.
