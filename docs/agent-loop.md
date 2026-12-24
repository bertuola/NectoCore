# Agent loop

Every task given to an agent in this repository ends the same way. A task
prompt says "follow docs/agent-loop.md" and names its own scope; this file
says how to finish.

## Before starting

- Work on the branch you were started on. Never commit to `main`.
- Read the proposal the task names (`docs/inputs/…`) and `docs/design.md`
  where the task touches a recorded decision.

## Definition of done

1. **Implement** only what the task asks. A move changes no behaviour and no
   test assertion; a behaviour change follows the Spec Kit workflow instead.
2. **Check locally:** `scripts/check.sh` (default mode). Use `full` when the
   task touches `apps/nf/opendsc_management`, `apps/nf/opendsc_backup_cli`,
   or anything the management calls.
3. **Commit** with a message that says what changed and why. One commit per
   logical part when the task lists parts.
4. **Push** the branch: `git push -u origin HEAD`.
5. **Open the pull request** if none exists: `gh pr create --fill`.
6. **Wait for CI:** `scripts/ci_wait.sh`.
   - Exit 0: done, go to step 8.
   - Exit 1 with `NEW FAILURE` lines: read the job log
     (`gh run view <run> --log-failed`), fix the cause, commit, push, and
     run `scripts/ci_wait.sh` again.
   - The script reruns known flaky failures once by itself.
7. **Stop after three red CI rounds** on the same task, or at once if the fix
   would change product behaviour, a test assertion, or anything outside the
   task's scope. Report what failed and what you tried.
8. **Report** in a short summary: what changed, the local counts (EUnit
   tests, CT passed/skipped, management passed), the CI result, the pull
   request link, and anything a reviewer should look at first.

## Never

- Merge a pull request, push to `main`, force-push, or delete branches.
- Change GitHub settings, secrets, or rulesets.
- Add a test case to `test/flaky-tests.txt` to make CI green. Only a person
  adds entries there, after seeing the case pass on rerun.
- Change an assertion to make a test pass.
