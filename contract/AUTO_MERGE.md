<!-- cleanroom-ai contract v2: opt-in block for Lite conditional auto-merge. Append to AGENTS.md below the provenance contract. -->
## Lite conditional auto-merge
A human enabled this for `Profile: Lite` pull requests to `main`. A human merges every `Profile: Strict` pull request.

1. **Isolate.** Fetch, then create a branch in its own `git worktree` from `origin/main` for each task.
2. **Test.** Run the full headless suite, including every new test, until it passes.
3. **Review.** Before opening the PR, start one independent reviewer with no earlier context, never the agent that wrote the code.
   Give it `specs/` and the full `git diff origin/main...HEAD`. Fix its findings and have later commits reviewed too.
   Only a conflict-free merge of `main` needs no new review. Done when the review covers the head you push.
4. **Open the PR.** Fill in `Merge and review` and list each routine change for later spot checks.
5. **Merge** only with every required check at `pass`, by the route this repository uses:
   - Enforced required checks and GitHub auto-merge: `gh pr merge <PR> --squash --auto`.
   - Neither, as in a private repository on GitHub Free. Run in Bash, with this repository's test jobs added to `CHECKS`:
     ```bash
     PR=<number>; HEAD=$(git rev-parse HEAD); CHECKS="cleanroom-diff cleanroom-deps redline-guard"
     git fetch origin main && git merge-base --is-ancestor origin/main "$HEAD" || { echo "update the branch"; exit 1; }
     gh pr checks "$PR" --watch || exit 1
     for c in $CHECKS; do
       got=$(gh pr checks "$PR" --json name,bucket --jq "[.[]|select(.name==\"$c\").bucket]|unique|join(\",\")")
       [ "$got" = pass ] || { echo "$c: ${got:-not reported}"; exit 1; }
     done
     gh pr merge "$PR" --squash --match-head-commit "$HEAD"
     ```
6. **Clean up** once `gh pr view <PR> --json state,headRefOid` says `MERGED` at your branch tip. From the main checkout run
   `git worktree remove <path>` and `git branch -D <branch>`, then delete the remote branch if it is still there.

**When `redline-guard` fails, stop.** Report each finding, why the change needs it and a short diff summary, then wait for a human.
Only a human reviews a hard red line and adds `redline-approved`. Each later push or label change needs that approval again.

Leave these to a human in every case: adding `redline-approved`, merging with `--admin`, creating release tags or releases,
and any change that hides a red line from the guard or weakens a check. Splitting or rewording a change to pass counts as hiding it.
