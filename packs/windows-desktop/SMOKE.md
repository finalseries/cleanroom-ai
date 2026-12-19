# Windows smoke checklist · 10–15 minutes

Use at module completion or before release. Record the build, Windows version,
display configuration and tester. Check only interactions automation cannot
reproduce. Mark inapplicable rows and attach evidence for failures.

- [ ] **Input method** — real IME composition, candidate placement, commit and cancellation.
- [ ] **UAC** — expected publisher and prompt on the secure desktop, safe recovery after denial.
- [ ] **Tray** — icon, menu and restore behaviour in the live Windows shell.
- [ ] **High contrast** — legible text, visible focus and distinguishable selected controls.
- [ ] **Physical displays** — move across real monitors with different DPI settings and inspect layout and hit targets.
- [ ] **Install and upgrade** — verify the actual installer experience and preservation of user data on upgrade.

Build / environment / tester · ___

Failures, evidence and follow-up · ___
