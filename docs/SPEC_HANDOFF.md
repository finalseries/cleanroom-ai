# Spec hand-off checklist

## 1. Scope

A review aid for a human. It reduces what crosses from research to implementation. It establishes
nothing legally. **Not legal advice.**

## 2. Shape of a requirement

Each requirement in `specs/` has:

- an **ID**;
- the **observable behaviour**: inputs, outputs, errors;
- **one citation**: a section of a public standard, an official document URL, or a black-box observation
  with the procedure used to make it.

## 3. Reviewer checklist

Run it per requirement.

- [ ] Does the cited source by itself determine this behaviour? If another conforming implementation could
  do it differently, it is an internal design choice: delete it and leave it to the implementer.
- [ ] No private state ordering, pass sequence or step-by-step algorithm described in prose.
- [ ] No magic constants, unless the cited standard or wire format defines them.
- [ ] No internal identifiers, no module or file layout. No verbatim error strings or log messages unless
  they are part of the public interface, cited.
- [ ] No reference code or pseudo-code of any length. Public API signatures only where interoperability
  needs them, cited.
- [ ] Tests cross as input/output vectors (data files) only. No reference test code, test names or test
  structure. Each expected value comes from the standard or from a recorded black-box run.

## 4. Answering gaps

An implementer who hits a gap appends a question to `specs/GAPS.md`. Answer it by amending `specs/` with
a citation, and mark the entry resolved with the id of the requirement that answers it. Never answer with
how the original does it internally.

## 5. Record in the pull request description

- Sources consulted.
- Who wrote the spec, and who reviewed it.
- Tools and models used on the research side.

## 6. Solo note

If the writer and the reviewer are the same person, say so in the pull request. That is not a two-party
process.
