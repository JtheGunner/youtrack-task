# Dependencies and the queue — `/youtrack-task all --auto-merge`

Issues that build on each other are worked in order: a dependent issue starts
only after its prerequisites are merged, on top of that state. Bound by the
**Guardrails** in `SKILL.md`; `reference/batch.md` still defines triage, setup,
workers, review, PRs and merge.

In this file `<BASE>` is the one base branch of the run, the first that exists:

| Source | `<BASE>` |
| --- | --- |
| `git symbolic-ref --short refs/remotes/origin/HEAD` | its output without `origin/` |
| `origin/main` | `main` |
| `origin/master` | `master` |
| none of these | stop the run and say so |

## When the queue applies

| Run | Flow |
| --- | --- |
| `MERGE=off` | `reference/batch.md` as written; nothing in this file applies |
| `SCRIPTS=missing` | `reference/batch.md` as written: no dependency scheduling, dependent issues stay *blocked* |
| without subagent support | the same: no dependency scheduling, dependent issues stay *blocked* |
| `MERGE=on`, `DECIDE=off`, no ready row has a prerequisite | `reference/batch.md` as written, with the verdicts of "Dependencies" |
| `MERGE=on` and (a ready row has a prerequisite, satisfied or not, or `DECIDE` not `off`) | **queue run**: "Start confirmation", "Queue", "Integrate" and "Failure" below |

"Dependencies" applies to every `MERGE=on` run with the scripts on disk; the
prerequisites come from it.

## Dependencies

Do this in triage, before the table is printed. A **candidate** here is a row
that is *ready*, or goes to a decider (`reference/decide.md`), without looking at
its dependencies. Steps 1 and 2 cover every candidate and come before any decider
is dispatched; step 3 follows the deciders.

1. **Prerequisites.** Only YouTrack's *Depend* link counts. For each candidate
   `X`: `search_issues` with `is required for: X`, every page (20 per call,
   `offset` 0, 20, 40, … until a page has fewer than 20). `depends on: X` is the
   opposite direction (the issues that wait for `X`): never use it here.
2. **Satisfied outside the run.** Check every prerequisite found:

   | Check | Satisfied |
   | --- | --- |
   | the issue is resolved | yes |
   | unresolved, its State is `testing_state` and `gh pr list --state merged --base <BASE> --limit 500 --json headRefName` has a head branch whose first `ISSUE_ID_RE` match is that ID | yes |
   | anything else, or `gh` fails: `testing_state` alone, or a merged PR of an issue in another state (a reopened one) | no |

   An issue of this run is never satisfied by an older PR (`plan-order` ignores
   `--satisfied` for an ID that has an input line): a reopened prerequisite is done
   again before its dependents start.
3. **Order.** The **input lines** of the run are one line per issue that is ready
   without looking at its dependencies (*ready* or `ready (decide)`): its ID, then
   its prerequisite IDs. This is the only definition. Every `plan-order` call of
   the run gets all of them, also those it blocks and those dropped, merged or
   failed later. The one exception is step 5: once issues are deferred, the input
   lines are those of the selected issues. The CSV value has commas only, no
   whitespace or newlines; leave the flag out when nothing is satisfied.

   ```bash
   <skill-dir>/scripts/plan-order --satisfied PROJ-1,PROJ-2 <<'ISSUES'
   PROJ-3 PROJ-1
   PROJ-4 PROJ-3
   ISSUES
   ```

4. **Verdicts.** Take them from the output, not from your own reading of the
   links:

   | Output | Verdict of the row |
   | --- | --- |
   | `BLOCKED=<ID> <prerequisite>` | *blocked*; the reason names that prerequisite |
   | `BLOCKED=<ID> cycle` | *blocked*; the reason is a dependency cycle |
   | `ERROR=` | stop the run and show the line |
   | every other ready row | unchanged |

5. **Limit per run** (`reference/batch.md` step 1). With more rows still ready than
   `BATCH_MAX_ISSUES`, select that many by `LEVEL=` of the output: level 1 first,
   candidate order within a level. A prerequisite has a lower level than its
   dependents, so it is selected before them. Every other ready row is
   `deferred`. Then run `plan-order` again with only the selected input lines; its
   `LEVEL=` lines are the order of this run. A deferred issue is not in the run
   file, gets no comment and is never *needs-human* or `--failed`. A row that was
   *blocked* stays *blocked* in the table. Which flow applies ("When the queue
   applies") does not change with the selection.

6. **Earlier PR.** For each row still ready, take its branch (an existing one:
   `git branch --list '*<ID>-*'`, else the name per `reference/branching.md`) and
   run `gh pr list --head <BRANCH> --state all`. Any PR → the issue is still
   worked and reviewed, but the table and the confirmation name it as *will not be
   merged*, with the issues that wait for it. It fails at integrate ("Failure"),
   where `reference/batch.md` step 6 neither pushes nor merges such a branch.

## Start confirmation

One question, instead of the batch confirmation of `reference/batch.md` step 1.
It contains:

- the order: the `LEVEL=` lines, and for each issue what it waits for (issues of
  one level can run at once). Deferred issues are not part of the order or of this
  question;
- the words that it covers **push, PR and merge** and that no diff is shown
  before pushing;
- the *will not be merged* issues. With `DECIDE=auto` these include every issue
  that is not merge-eligible (`reference/decide.md`, "Merge eligibility");
- the decision content of `reference/decide.md` ("Start confirmation"):

  | `DECIDE` | The question also has |
  | --- | --- |
  | `off` | nothing more |
  | `ask` | the critical points and derived criteria |
  | `auto` | the number of technical and critical decisions per issue |

The user may drop rows; deferred issues do not move up. Dropped rows go to
`--failed`: run `plan-order` again and print the resulting order and what is now *blocked*, without a second question.
A **confirmed issue** is an input line that is neither dropped nor in a
`BLOCKED=` line of that call. A queue run then creates its run file ("Run file").

`--dry-run` prints the order (the `LEVEL=` lines) with the table and stops.

## Queue

Per issue: `waiting → setup → work → review → integrate → merged`, or
`needs-human`, or `blocked`.

**The script decides what starts.** After every event (a worker report, a review
result, a merge, a failure) run `plan-order` again and act on its `READY=` lines,
never from memory. Pass the input lines ("Dependencies" step 3) every time:

| Flag | Value |
| --- | --- |
| `--satisfied` | the prerequisites satisfied outside the run |
| `--merged` | issues of this run merged by this run |
| `--running` | set up or started, not yet merged or failed |
| `--failed` | ended as *needs-human*, or dropped at the confirmation |

No `READY=` line and nothing running (no worker, review or integration) → the run
is over: report (`reference/batch.md` step 5).

### Run file

The run keeps its state in a file of its own, so that it survives a compaction
and a second run in the same clone cannot touch it. `queue-state` is the only way
to write or read it: never create, edit or read the file directly. An `ERROR=`
line stops the run.

Right after the start confirmation, create it:

```bash
<skill-dir>/scripts/queue-state new <<'STATE'
settings MERGE=on DECIDE=ask max=3
satisfied PROJ-1
input PROJ-3 PROJ-1
input PROJ-4 PROJ-3
STATE
```

Then print `RUN=<id>` from its output, and start every later status line about
the queue with it.

"Append" in this file means
`<skill-dir>/scripts/queue-state add --run <id> <line>`:

| Line | Written |
| --- | --- |
| `settings MERGE=on DECIDE=<off\|ask\|auto> max=<n>` | by `new`, once: the values of this run |
| `satisfied <ID>` | by `new`, one per `--satisfied` ID |
| `input <ID> [<PREREQUISITE-ID> ...]` | by `new`, one per input line |
| `dropped <ID>` | by `new`, one per dropped row |
| `blocked <ID>` | by `new`, one per `BLOCKED=` line; later appended per new one |
| `started <ID>` | before its setup |
| `pr <ID> <number>` | after `gh pr create` returns the number |
| `merged <ID>` | after its merge |
| `failed <ID>` | when it becomes *needs-human* |

`new` adds the first line, `start <UTC time>`, itself.

**After a compaction**, before the next action, take the `RUN=` id printed
earlier. If it is lost, run `<skill-dir>/scripts/queue-state list` and take the
run whose `CONFIRMED=` IDs are the ones confirmed in this session; if none or
more than one matches, stop and say so. Then run
`<skill-dir>/scripts/queue-state show --run <id>` and rebuild the input from it,
cross-checked with
`gh pr list --state all --base <BASE> --limit 500 --json number,headRefName,state,mergedAt`:

| Input | Rebuilt from |
| --- | --- |
| input lines, `--satisfied` | the `input` and `satisfied` lines |
| `MERGE`, `DECIDE` (merge eligibility), `--max` | the `settings` line |
| `--merged` | `merged` lines, and a `pr` line whose PR is merged. The PR must have `mergedAt` later than `start`: an older PR never counts |
| `--failed` | the `failed` and `dropped` lines, nothing else (not the issue comments) |
| `--running` | `started` issues, neither merged nor failed, with a worker or integration actually in progress, or `DONE` or `PASS` and not yet integrated, with or without a PR; a worktree alone does not count. When in doubt, it is not running: setup resumes it |

**A failed fetch** leaves a stale ref. This holds for every `git fetch` in this
file:

| Seen | Do |
| --- | --- |
| `git fetch` exits 0 | go on |
| it exits non-zero | retry once |
| the retry fails too | the issue is *needs-human*; never run `branch-overlap` or start a worker on a stale ref |
| `NOTE=git fetch origin <base> failed` from `setup-workspace` (it still exits 0) | the same failure: fetch again as the retry. It succeeds → `branch-overlap` as in step 3 below, for the new branch too. It fails → *needs-human* |
| the fetch after a merge ("Integrate" step 5) still fails | the exception: the merged issue stays merged, go on; the next setup's fetch decides |

**Setup** happens when an issue is `READY` and fewer than `--max` workers run
(`--max` limits workers, fix and update rounds included). Serially, per issue:

1. Append `started <ID>`, then `git fetch origin <BASE>`, so a new branch starts
   from the merged state.
2. `reference/batch.md` step 2 (workspace with `--base <BASE>`, pickup write-back,
   decision comment). The workspace result is handled by this table, not by the
   stop-`all` rules there:

   | `setup-workspace` result | Do |
   | --- | --- |
   | `MODE=worktree` | go on |
   | `MODE=existing-worktree` | `DIR` is the main checkout (the first `worktree` line of `git worktree list --porcelain`) → *needs-human* for this issue only: a queue run never works in the user's checkout. Else go on, as a resume |
   | `MODE=existing-branch` | `git worktree add <path> <BRANCH>`, with the path in its `NOTE=` line and its `BRANCH=`. It succeeds → `DIR` is that path, go on as a resume. It fails → *needs-human* |
   | `MODE=inplace`, `ERROR=`, anything else | *needs-human* for this issue only; the run goes on |

3. A resumed branch or worktree:
   `<skill-dir>/scripts/branch-overlap --base origin/<BASE> --dir <DIR>`.

   | Output | Do |
   | --- | --- |
   | `BEHIND=no` | start the worker |
   | `BEHIND=yes` | update round first, then the worker |
   | `ERROR=` | the issue is *needs-human* |

**Update round:** the main session has fetched; it dispatches one
`ticket-worker` with the issue's original briefing plus: *"Update round: run
`git merge origin/<BASE>` in the worktree, resolve conflicts, including changelog
and version entries per the project's rules, run the full suite, commit."* No
rebase. Its report is handled here (in "Integrate": by the table there), not by
the table of `reference/batch.md` step 3:

| Update round before the issue's worker reports | Do |
| --- | --- |
| `DONE` with a green test run | start the issue's worker (no review yet) |
| anything else | the issue is *needs-human* |

**Base.** In a queue run every review, diff and overlap computation, the first
review included, passes `origin/<BASE>` as the base, and so does the worker
briefing: the local branch is stale after the first merge. The PR base stays
`<BASE>`.

## Integrate

Only an issue whose review gate (`reference/batch.md` step 4) ended in `PASS` is
integrated, **one issue at a time**: start the next only when this one is merged
or *needs-human*. Workers and reviews of other issues go on meanwhile.

Every "needs-human" here means "Failure" below. `<SHA>` is the stamped SHA: the
`SHA=` line of `<skill-dir>/scripts/review-stamp check --id <ID> --dir <DIR>`,
taken only when it says `REVIEW=PASS` and `INDEPENDENT=yes` (any other result is
handled as `reference/batch.md` step 6 sub-step 1 says). `<n>` is the number on
the issue's `pr` line in the run file.

| Run file, for this issue | Start at |
| --- | --- |
| no `pr` line | step 1 |
| a `pr` line (after a compaction) | the table of step 2, then step 3, after the push of step 6 sub-steps 1 and 2 if the PR head is not `<SHA>`. The extra update round of step 4 counts as used |

1. **Before the push.** `git fetch origin <BASE>`, then
   `<skill-dir>/scripts/branch-overlap --base origin/<BASE> --dir <DIR>`:

   | Output | Do |
   | --- | --- |
   | `OVERLAP=no`, whatever `BEHIND` says | step 2 |
   | `OVERLAP=yes` | update round and review (table below), then step 2 |
   | `ERROR=` | needs-human |

2. **Push and PR:** `reference/batch.md` step 6, write-back included. Append
   `pr <ID> <n>` as soon as `gh pr create` returns the number. Then:

   | Merge eligibility (`reference/decide.md`) | Do |
   | --- | --- |
   | eligible (with `DECIDE=off` every issue is) | step 3 |
   | not eligible | needs-human at once, with "decision not checked by you": no check wait; the PR stays open |

3. **Wait** for the required checks, **at most 30 minutes**. Note `date +%s` when
   the wait starts and compare with it. Wait about a minute before the first
   poll, then about once a minute run
   `gh pr view <n> --json headRefOid,mergeable,mergeStateStatus,reviewDecision`
   and `gh pr checks <n> --required`. A required check that is skipped or neutral
   counts as passing, as GitHub treats it. `gh pr checks` exits 8 while a check is
   pending; it exits 1 with `no checks reported` (no check of any kind) or
   `no required checks reported` when there is nothing to list, and neither
   message is a `gh` failure. Take the first row that applies:

   | Seen | Do |
   | --- | --- |
   | `headRefOid` is not `<SHA>` yet | pending |
   | `reviewDecision` is `CHANGES_REQUESTED` or `REVIEW_REQUIRED` | needs-human: a review this run cannot give |
   | `mergeable` is `CONFLICTING` or `mergeStateStatus` is `BEHIND`, on two polls in a row | step 4 now |
   | the same on this poll only | pending |
   | a required check failed or was cancelled | needs-human |
   | `no checks reported` or `no required checks reported`, within the first 5 minutes of the wait | pending: they may not be registered yet |
   | either message after that | needs-human: "no required checks — merge manually" |
   | exit 8: a required check is pending | pending |
   | every required check passes, at least one, and `mergeStateStatus` is `CLEAN` | step 4 |
   | the checks pass, `mergeStateStatus` is `UNSTABLE`, `BLOCKED` or `UNKNOWN` | pending: an optional check still runs, or a required one is not registered yet |
   | anything else, another `gh` failure included | pending |

   *Pending* = ask again; after 30 minutes the issue is needs-human.

4. **Before the merge.** `git fetch origin <BASE>`, then
   `<skill-dir>/scripts/branch-overlap --base origin/<BASE> --sha <SHA> --dir <DIR>`:
   GitHub reports `CLEAN` for a moved base unless it requires up-to-date branches.
   Read the PR again (`gh pr view`, as in step 3); a `BEHIND` or `CONFLICTING`
   seen only once is read a second time a minute later. Take the first row that
   applies:

   | Seen | Do |
   | --- | --- |
   | `ERROR=` | needs-human |
   | `OVERLAP=yes`, or `BEHIND` or `CONFLICTING` on two reads in a row, first time | the extra update round: update round and review (table below), then push the new `<SHA>` (`reference/batch.md` step 6, **sub-steps 1 and 2 only**: plain push, the PR exists), then step 3 with a new 30 minutes |
   | any of these a second time | needs-human |
   | every condition of `reference/batch.md` step 7 holds | step 5 |
   | anything else | needs-human |

5. **Merge** with `gh pr merge <n> --merge --match-head-commit <SHA>`, per step 7.
   Then read `gh pr view <n> --json state`:

   | Result | Do |
   | --- | --- |
   | the host refuses the merge | needs-human |
   | `gh pr merge` succeeded, `state` is not `MERGED` (merge queue: only enqueued) | report "queued by the host, not yet merged"; needs-human |
   | `gh pr merge` fails for any other reason, and `state` is not `MERGED` or cannot be read | needs-human |
   | `state` is `MERGED`, also after such a failure | the three steps below |

   1. append `merged <ID>`, then `git fetch origin <BASE>`;
   2. post the issue's completion comment (`reference/batch.md` step 5), worded
      *merged*;
   3. run `plan-order` again with the ID in `--merged`: the issue is satisfied and
      newly `READY=` issues enter the queue.

**Update round and review** (steps 1 and 4). The update round takes the next free
worker slot, before any new issue's worker:

| Report of the update round | Do |
| --- | --- |
| `DONE` with a green test run | the review gate (`reference/batch.md` step 4) on the new HEAD, `base = origin/<BASE>`; go on only on `PASS`, else needs-human |
| anything else, an unresolved conflict included | needs-human |

`<skill-dir>/scripts/sweep-worktrees` and the offer of `done` (step 7) run once,
when the run is over, not after each merge.

## Failure

A dependent issue waits until its prerequisite is merged, so **every issue this
run will not merge is *needs-human*** and goes to `--failed`, whatever the
reason. Among them:

| When | Case |
| --- | --- |
| setup, work | no workspace ("Queue", setup results), failed setup write, parked worker question, failed update round |
| any `git fetch` | it failed twice (not the fetch after a merge) |
| review | failed or `BLOCKED` review |
| "Integrate" | `branch-overlap` `ERROR=`, failed update round or review after it, a second update round needed once the PR exists, merge not confirmed |
| `reference/batch.md` step 6 | an earlier PR for the branch, a protected or base branch name, a rejected push, a failed `gh pr create` |
| `reference/batch.md` step 7 | red, missing or late checks, not merge-eligible, any other merge condition not met, host refuses the merge |

1. Append `failed <ID>` and post its status comment (`reference/writeback.md`) at
   once.
2. Run `plan-order` again. A `BLOCKED=` line is new when the run file has no
   `blocked <ID>` line for it, that is, the previous run of the script did not
   print it. Post a status comment that names the prerequisite only for a
   confirmed issue whose `BLOCKED=` line is new, then append `blocked <ID>`.
3. Go on with the independent issues.

The final report lists per *blocked* issue the prerequisite that stopped it. A PR
that was opened stays open.
