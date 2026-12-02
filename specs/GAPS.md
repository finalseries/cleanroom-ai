# Spec gaps

Questions the implementation could not answer from `specs/`. The gap gate reads this file.

Each entry is a level-2 heading with the gap id, then a `Status:` line (`open` or `resolved`), then a
`Question:` line. A resolved entry also names the requirement in `specs/` that answers it:

    ## GAP-<nn>
    Status: resolved
    Question: <one question>
    Spec: <requirement id>

An agent appends the question only, with `Status: open`, and puts the matching marker in the code.
A human answers by amending `specs/` and marking the entry resolved; the marker comes out of the code in
the pull request that implements the answer. Protected CI rejects any open entry and any marker outside
`specs/`, so `main` never holds an open gap.

Entries start below.

## Notes
The open question is below.

### GAP-02
Status: open
Question: Which byte order does the header use?
