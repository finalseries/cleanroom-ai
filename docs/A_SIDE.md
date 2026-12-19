# A side · Write the spec

## Choose a mode

| Mode | Allowed research inputs | What to record in the PR |
|---|---|---|
| **Black-box** | Public documents and observations from using the product. No source code or reverse-engineering output. | Name the mode and sources. Cite one source per requirement. Skip the per-requirement sanitisation checklist. |
| **Derived** | Research involved an existing implementation or reverse-engineering output. | Name the mode, sources, writer, reviewer, research tools and models. Disclose solo work. Run the checklist below for every requirement. |

If the writer and reviewer are the same person, say so explicitly. A solo review
cannot establish two-party independence. This guide is an engineering aid only.

Follow the [isolation recipes](ISOLATION.md) before research begins. Keep source
material, working notes and model history on A. Only reviewed `specs/` crosses to
[B](B_SIDE.md) through a pull request. Record provenance in the
[PR description](../templates/pull_request_template.md) without pasting source material.

## Write a short specification

Start from the [spec template](../templates/specs/SPEC.md). Cover core requirements,
boundaries, explicit exclusions, key acceptance scenarios and the required SAFE rows.
Give each requirement an ID, observable inputs, outputs and errors, and **one citation**
to a public standard section, an official document URL or a recorded black-box
observation with the procedure used. Use thresholds a tester can measure externally.
For example, state what remains visible after cancellation and leave the storage
mechanism to B.

## Derived mode checklist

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

- [ ] Remove private key names and private formats. Keep only externally observable,
  cited interface fields needed for interoperability.

## Answering gaps

An implementer who hits a gap appends a question to `specs/GAPS.md`. Answer it by amending `specs/` with
a citation, and mark the entry resolved with the id of the requirement that answers it. Never answer with
how the original does it internally.
