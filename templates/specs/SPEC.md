# Specification · <feature>

A-side mode (Black-box or Derived) · <mode>

Give each requirement, including each safety requirement, one source. Cite a public
section or URL, or record the environment, procedure and observed result. State only
behaviour that another person can measure from outside the system.

## Core requirements

| ID | Input or action | Observable result or error | Source |
|---|---|---|---|
| REQ-01 | | | |

## Boundaries

| ID | Limit or exceptional input | Result at and beyond the limit | Source |
|---|---|---|---|
| EDGE-01 | | | |

## Out of scope

- <What this feature deliberately leaves out>

## Key acceptance scenarios

| Requirement | Starting conditions | Action or input vector | Expected observable result |
|---|---|---|---|
| REQ-01 | | | |

## Required safety invariants

Complete every row. Give an observable acceptance case and one source for each.
If the feature cannot encounter a condition, explain why and cite the scope.

| ID | Invariant | Acceptance case | Source |
|---|---|---|---|
| SAFE-01 | No accidental deletion. Cancelling or failing an operation preserves existing data. | | |
| SAFE-02 | No silent truncation. Show the user when input exceeds a limit and preserve the original data. | | |
| SAFE-03 | Confirmation dialogs default to Cancel. Accepting the default leaves data unchanged. | | |
| SAFE-04 | Credentials and private keys never enter version control, including fixtures and examples. | | |
