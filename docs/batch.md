# 🤖 Work through many issues at once (`all`)

```text
/youtrack-task all [ID ...] [--decide [ask|auto]] [--max N] [--no-review] [--dry-run] [--auto-merge]
```

One command instead of briefing the agent by hand. Back to the
[README](../README.md) · [Usage](./usage.md) · [Troubleshooting](./troubleshooting.md).

```text
 triage ──▶ setup ──▶ work (parallel) ──▶ review ──▶ report ──▶ PRs ──▶ merge*
 you OK     worktree   one worker/issue    fresh      table     you OK   *only with
 once       per issue  TDD, local commits  reviewer   + overlap          --auto-merge
```

| # | Phase | What happens |
|:-:|-------|--------------|
| 1 | 🔍 **Triage** | Read-only. Each candidate is sorted into *ready*, *needs-human* or *blocked* and shown in one table. You confirm once. `--dry-run` stops here. |
| 2 | 🛠️ **Work** | Each ready issue gets its own worktree and its own `ticket-worker` agent (at most `--max`, default 3, at a time). |
| 3 | 🧪 **Independent review** | A fresh `ticket-reviewer` per issue checks the result. |
| 4 | 📊 **Report and PRs** | A table with verdicts, files touched and overlap warnings. After one more confirmation the main session pushes and opens the PRs; the issues move to Testing. |
| 5 | 🔀 **Merge** | Never, unless you pass `--auto-merge`. |

With `--auto-merge`, linked issues run in order and each PR is merged as soon as
it is ready, see [Dependency chains](#-dependency-chains).

## Phase details

### 1. Triage

- **Candidates:** the IDs you name, else the issues matching `batch_query`. The query
  is limited to this repo's YouTrack project and read page by page.
- One run works on at most `batch_max_issues` issues, see
  [Limit per run](#-limit-per-run).
- If nothing is *ready*, the table is all you get: no follow-up question.
- Issues are **never** run unattended when they are tagged `manual`, lack acceptance
  criteria, have open questions, are of architectural size, or touch servers /
  network / secrets / data stores. [`--decide`](#-let-open-points-be-decided---decide)
  changes that for the first three; the rest stays.
- An issue that depends on an unresolved issue is *blocked*. With `--auto-merge`
  it can run after that issue, see [Dependency chains](#-dependency-chains).

### 2. Work

- Workers use TDD, commit locally in English, and never push, merge or write to
  YouTrack.
- A worker that hits ambiguity stops and reports a question instead of guessing.

### 3. Independent review

- It is the same review gate every task goes through. The reviewer sees only the
  issue, its acceptance criteria and the diff, never the worker's report or
  reasoning, and re-runs the tests itself.
- `CHANGES_REQUESTED` triggers a fix and a *new* reviewer, up to `review_rounds`
  (default 2). Then the issue is handed back to you. If the reviewer was blocked by the
  guard (a command it needed is not on its allowlist), the issue is handed back at once,
  without a fix round, with the commands listed — see
  [Troubleshooting](troubleshooting.md), section *Hooks*.

### 4. Report and PRs

- Overlap warnings flag files changed by more than one issue, i.e. likely merge
  conflicts.
- Only issues that passed review qualify.

### 5. Merge

With `--auto-merge`, the run merges only PRs *it created* that meet all of these:

- the head commit is exactly the one the reviewer passed
- at least one required check exists and all checks are green
- the PR is `CLEAN`
- no file overlaps with another issue of the run (a
  [dependency queue](#-dependency-chains) updates the branch instead)

PRs are merged one by one, re-checking each time. The run never uses admin bypass,
never deletes remote branches, and leaves a PR open if the host refuses.
`--auto-merge` is refused together with `--no-review` or without subagent support,
since a merge needs an independent review.

With `--decide`, an issue must also be merge-eligible, see below.

> [!WARNING]
> `--auto-merge` lets the agent change your default branch. Use it only on
> repositories with branch protection (required checks / reviews) and a token that
> cannot force-push. Those server-side rules, not the plugin, are the real safety
> net.

---

## 📏 Limit per run

A large batch is worked in stages, so that the main session does not fill up with
reports. One run takes at most `batch_max_issues` issues (default `10`;
projected from runs with 12 to 15 issues and compaction at about 367k tokens,
that needs at most two compactions of the session for a run without added
tasks). The limit also applies to IDs you name
and without subagent support.

| Topic | Behaviour |
|-------|-----------|
| Which run | The first ready issues, in the order you named them or the query returned them. A [dependency queue](#-dependency-chains) takes prerequisites first. |
| The rest | Shown as `deferred` in the triage table, also with `--dry-run`. Nothing is written to YouTrack. |
| Follow-up | The table and the final report print `/youtrack-task all <deferred IDs>` with your flags. Run it when this run is done. |
| Dropped rows | Dropping an issue at the confirmation does not move a deferred one up. |

Finished issues are also condensed in the session: only status, branch, files,
review rounds, a one-line test result, the PR number and open findings are kept.

---

## 🔗 Dependency chains

With `--auto-merge`, `all` can work issues that build on each other. A dependent
issue starts only after its prerequisites are merged, on top of that state.

```text
 PROJ-1 ──merged──▶ PROJ-2 ──merged──▶ PROJ-4      one chain
    └─────merged──▶ PROJ-3                         PROJ-2 and PROJ-3 can run at once
```

### When it applies

| Run | Dependent issues |
|-----|------------------|
| without `--auto-merge` | stay *blocked* |
| `--auto-merge`, a ready issue has a prerequisite | worked in order by the queue |
| `--auto-merge --decide`, linked or not | every issue goes through the queue |
| `--auto-merge`, no prerequisites and no `--decide` | nothing to order: the normal flow |
| without subagent support or the bundled `scripts/` | stay *blocked* |

- **Only YouTrack's *Depend* link counts** (*depends on* / *is required for*).
  *Relates*, subtasks and text in the description do not order anything.
- A prerequisite outside the run is satisfied when it is resolved, or it is in
  *Testing* and a merged PR into the default branch has its ID in the branch
  name. A reopened issue with an old merged PR does not count. Otherwise the
  issue waiting for it is *blocked*.
- A dependency cycle blocks its issues and everything that depends on them.

### The run

1. **One question.** The start confirmation shows the order and covers push, PR
   and merge. **You see no diff before the push.** You can drop issues.
   `--dry-run` prints the order and stops. "No further input" assumes that the
   session may run `git push`, `gh pr create` and `gh pr merge` without a
   permission prompt.
2. **Work.** Issues whose prerequisites are merged run in parallel, up to `--max`.
3. **Integrate, one issue at a time.** An issue that passed review is pushed,
   waits for its required checks and is merged. Then its dependents start.

| Step | What to expect |
|------|----------------|
| 🔁 Update round | If the default branch changed a file the issue's branch also changed, the branch takes it in, runs the tests and gets a **new review**. This costs an extra review. Once the PR exists, one more such round is allowed, also when GitHub reports the branch as behind or conflicting. |
| ⏳ Check wait | At most **30 minutes** for the required checks (again after an update round). A PR without any required check is not merged. |
| 💾 Restart safety | Each run keeps its state under `.git/youtrack-task/queue/`, so it survives a context compaction. |

### What stops a chain

An issue the run will not merge is reported as *needs-human*. **Only the issues
that depend on it become *blocked***; independent ones go on. Typical causes:

- the worker stops with a question, or the review does not pass
- a check fails or is still pending after 30 minutes, there is no required check,
  or the host asks for a review or refuses the merge
- the branch already had a PR before the run (it is reviewed, not merged)
- with `--decide`, the issue is not [merge-eligible](#together-with---auto-merge):
  under `auto`, **a critical decision made by an agent is never merged**, and
  neither are derived criteria

Opened PRs stay open. To continue, get the stopped issue's PR merged, then run
`all --auto-merge` again. An issue stopped after its work started but before it had a
PR is *In Progress*, so a plain rerun skips it: see
[Troubleshooting](troubleshooting.md#-batch-all).

> [!TIP]
> For a long chain prefer `--decide ask` over `--decide auto`: you make the
> critical decisions at the start, so they do not stop the chain at its first link.
> In a repository without required checks, every chain stops at its first link.

---

## 🧭 Let open points be decided (`--decide`)

Without the flag, an issue with open questions or without acceptance criteria is
skipped. With it, a read-only `ticket-decider` agent lists the criteria and every
open point first.

| Mode | Who decides | Your part |
|------|-------------|-----------|
| `--decide` / `--decide ask` | you decide the critical points, agents the technical ones | one question at the start |
| `--decide auto` | agents decide everything that may be decided | the usual confirmation |

| Class | Examples | `ask` | `auto` |
|-------|----------|-------|--------|
| technical | structure, naming, error handling | agent | agent |
| critical | visible behaviour, interfaces, data model, new dependency, security, hard to reverse | you | agent, smallest reversible option |
| never decided | servers, network, secrets, data stores, deleting data, spending money, tags in `batch_skip_tags` | skipped | skipped |

- Every decision is posted on the issue before work starts, labelled `user` or
  `agent`, and listed in the PR under *Autonomous decisions*.
- A question that comes up during the work is decided by a new decider. A critical
  one parks the issue in `ask`.
- Answer a parked question in a comment on the issue, then run `all <ID> --decide` again.
  Only your own comments count.
- In `ask`, an issue with a critical point you leave unanswered is dropped from the
  run.
- `--decide` is refused with `--no-review`, with `review_before_pr = never` and
  without subagent support.

### Together with `--auto-merge`

The start question then also covers push, PR and merge, so the run can finish
without you. **You see no diff before the push.** A PR is merged only when nothing
in it is unchecked:

| Mode | Merged when |
|------|-------------|
| `ask` | you made every critical decision, and the criteria come from the issue or were shown to you |
| `auto` | agents made no critical decision, and the criteria come from the issue |

Other PRs stay open, reported as *decision not checked by you*.

> [!WARNING]
> With `--decide auto`, agents choose what gets built. A passing review shows that
> the code matches their criteria, not that the criteria are what you wanted. An
> agent can also misjudge a critical point as technical. Read the decisions.

---

## 🛡️ Guard hook

The plugin ships a `PreToolUse` hook that confines the worker and reviewer agents:

| Agent | Limits |
|-------|--------|
| both | No pushes, merges or PR creation. No network tools. No history rewriting such as `commit --amend` or `reset --hard`. |
| reviewer | Read-only. |
| worker | `Edit` / `Write` / `MultiEdit` may only touch files inside its worktree, never anything under `.git`. |

> [!NOTE]
> The hook needs `jq` and is a best-effort layer on top of the agents'
> instructions, not isolation. Interpreter one-liners (`python3 -c`, `node -e`) and
> package installs are not blocked, and tests the reviewer runs execute code of the
> branch under review. Server-side branch protection and a token without merge /
> force-push rights are the real boundary.

## 🔒 Enforce the review gate

> [!TIP]
> Want the gate enforced rather than just instructed? Set `review_gate_hook = "on"`
> in your config.

- The plugin's `require-review` hook then blocks `git push` and `gh pr create` for an
  issue branch (a branch whose name carries an issue ID) unless that exact commit
  has a review stamp. This also applies when you run them by hand or through `/ship`.
- `/youtrack-task pr --no-review` records a waiver and lets the push through.
- Default is `off`. It needs `jq` and is best effort.
- It cannot follow quoted or `$`-expanded push arguments and directories, so it
  rejects those: write the remote, refspecs and `cd` path out unquoted.
