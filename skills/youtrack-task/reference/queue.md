# Dependencies and the queue — `/youtrack-task all --auto-merge`

Issues that build on each other are worked in order: a dependent issue starts
only after its prerequisites are merged, on top of that state. Bound by the
**Guardrails** in `SKILL.md`; `reference/batch.md` still defines triage, setup,
workers, review, PRs and merge.

In this file `<BASE>` is the one base branch of the run:
`git symbolic-ref --short refs/remotes/origin/HEAD` without the `origin/`.

## When the queue applies

| Run | Flow |
| --- | --- |
| `MERGE=off` | `reference/batch.md` as written; nothing in this file applies |
| `SCRIPTS=missing` | `reference/batch.md` as written: no dependency scheduling, dependent issues stay *blocked* |
| without subagent support | the same: no dependency scheduling, dependent issues stay *blocked* |
| `MERGE=on`, `DECIDE=off`, `plan-order` prints `EDGES=0` | `reference/batch.md` as written, with the verdicts of "Dependencies" |
| `MERGE=on` and (`EDGES` above 0, or `DECIDE` not `off`) | **queue run**: "Start confirmation", "Queue", "Integrate" and "Failure" below |

"Dependencies" applies to every `MERGE=on` run with the scripts on disk; `EDGES`
comes from it.

## Dependencies

Do this in triage, before the table is printed. A row is ready here when it is
*ready* or `ready (decide)` without looking at its dependencies.

1. **Prerequisites.** Only YouTrack's *Depend* link counts. For each ready row
   `X`: `search_issues` with `is required for: X`, every page (20 per call,
   `offset` 0, 20, 40, … until a page has fewer than 20). `depends on: X` is the
   opposite direction (the issues that wait for `X`): never use it here.
2. **Satisfied outside the run.** A prerequisite that is not a ready row is
   satisfied when

   | Check | Satisfied |
   | --- | --- |
   | the issue is resolved | yes |
   | `gh pr list --state merged --base <BASE> --limit 500 --json headRefName` has a head branch whose first `ISSUE_ID_RE` match is that ID | yes |
   | anything else, `testing_state` alone included, or `gh` fails | no |

   A ready row is never satisfied by an older PR: a reopened prerequisite is done
   again before its dependents start.
3. **Order.** Feed every ready row into `plan-order`, one line per issue: its ID,
   then its prerequisite IDs. The CSV value has commas only, no whitespace or
   newlines; leave the flag out when nothing is satisfied.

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

5. **Earlier PR.** For each row still ready, take its branch (an existing one:
   `git branch --list '*<ID>-*'`, else the name per `reference/branching.md`) and
   run `gh pr list --head <BRANCH> --state all`. Any PR → the issue is still
   worked, but the table and the confirmation name it as *will not be merged*
   (`reference/batch.md` step 6 neither pushes nor merges such a branch), and they
   name the issues that wait for it.

## Start confirmation

One question, instead of the batch confirmation of `reference/batch.md` step 1.
It contains:

- the order: the `LEVEL=` lines, and for each issue what it waits for (issues of
  one level can run at once);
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

The user may drop rows. Dropped rows go to `--failed`: run `plan-order` again and
print the resulting order and what is now *blocked*, without a second question.

`--dry-run` prints the order (the `LEVEL=` lines) with the table and stops.

## Queue

Per issue: `waiting → setup → work → review → integrate → merged`, or
`needs-human`, or `blocked`.

**The script decides what starts.** After every event (a worker report, a review
result, a merge, a failure) run `plan-order` again and act on its `READY=` lines,
never from memory. Pass the same input lines every time, merged and failed issues
included:

| Flag | Value |
| --- | --- |
| `--satisfied` | the prerequisites satisfied outside the run |
| `--merged` | issues of this run merged by this run |
| `--running` | set up or started, not yet merged or failed |
| `--failed` | ended as *needs-human*, or dropped at the confirmation |

After a compaction, rebuild the input before the next action:

| Input | Rebuilt from |
| --- | --- |
| input lines | the confirmed issues; prerequisites and `--satisfied` again per "Dependencies" |
| `--merged` | `gh pr list --state merged --base <BASE> --limit 500 --json headRefName,mergedAt`: confirmed issues with a PR merged during this run (an older PR never counts) |
| `--running` | `git worktree list`: confirmed issues with a worktree, neither merged nor failed, whose prerequisites are all merged or satisfied |
| `--failed` | the status comments of this run |

**Setup** happens when an issue is `READY` and fewer than `--max` workers run
(`--max` limits workers, fix and update rounds included). Serially, per issue:

1. `git fetch origin <BASE>`, so a new branch starts from the merged state.
2. `reference/batch.md` step 2 (workspace with `--base <BASE>`, pickup write-back,
   decision comment).
3. A resumed branch or worktree:
   `<skill-dir>/scripts/branch-overlap --base origin/<BASE> --dir <DIR>`.

   | Output | Do |
   | --- | --- |
   | `BEHIND=no` | start the worker |
   | `BEHIND=yes` | update round first, then the worker |
   | `ERROR=` | the issue is *needs-human* |

**Update round:** a `ticket-worker` merges `origin/<BASE>` into the branch,
resolves conflicts (changelog and version entries per the project's rules), runs
the tests and commits. No rebase. A failed round makes the issue *needs-human*.

**Base.** In a queue run every review, diff and overlap computation, the first
review included, passes `origin/<BASE>` as the base, and so does the worker
briefing: the local branch is stale after the first merge. The PR base stays
`<BASE>`.

## Integrate

Integration follows `reference/batch.md` steps 4 to 7, one issue at a time.

## Failure

An issue that ends as *needs-human* (failed review, failed update round, red,
missing or late checks, not merge-eligible, host refuses the merge, failed setup
write) goes to `--failed`:

1. Post its status comment (`reference/writeback.md`) at once.
2. Run `plan-order` again. Every `BLOCKED=` issue depends on it, directly or
   indirectly: it is *blocked* and gets a status comment that names the
   prerequisite.
3. Go on with the independent issues.

The final report lists per *blocked* issue the prerequisite that stopped it. A PR
that was opened stays open.
