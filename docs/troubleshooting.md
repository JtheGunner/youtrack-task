# 🩺 Troubleshooting

Find your symptom, apply the fix. Back to the [README](../README.md).

**Jump to:** [Setup and connection](#-setup-and-connection) ·
[claude.ai](#-claudeai) ·
[Pickup](#-pickup) · [Issues and comments](#-issues-and-comments) ·
[Pull requests and review](#-pull-requests-and-review) ·
[Worktrees](#-worktrees) · [Batch (`all`)](#-batch-all) ·
[Hooks](#-hooks) · [Other agents](#-other-agents)

---

## 🔌 Setup and connection

| Symptom | Fix |
|---------|-----|
| "YouTrack MCP server isn't connected" | `YOUTRACK_MCP_URL` / `YOUTRACK_TOKEN` are not set in the shell that launched Claude Code, or your proxy blocks `/mcp`. Check `curl -H "Authorization: Bearer $YOUTRACK_TOKEN" "$YOUTRACK_MCP_URL"`. |
| MCP connects but writes fail with 403 | The token's user lacks permission on that project, or the token scope is wrong. |
| "There is no project named …" although the project exists | Fixed in 0.15.1: the skill searches by repo name first and, if needed, pages through *all* projects (the YouTrack MCP server returns only 20 per page) before claiming a project is missing. Update the plugin (`/plugin marketplace update youtrack-task`, then `/plugin update youtrack-task@youtrack-task`) and restart Claude Code. A project whose name differs from the repo name can always be named with `--project KEY`. |
| `config.toml` was not created or has no new options after an update | The sync runs once per plugin version at the start of a Claude Code session, so restart Claude Code after the update. A warning *"could not update …"* at the start means the config directory is not writable; fix that and start a new session, it tries again. Your previous file is kept as `config.toml.bak` whenever the sync changed something. |
| Scripts reported as missing (`SCRIPTS=missing`) | The skill was loaded without its `scripts/` directory, so it falls back to plain git in place. Install it as a plugin (or copy the whole skill directory) so `‹skill-dir›/scripts/read-config` exists. |
| Issues still come out in English although you write German | Almost always a stale plugin: third-party marketplaces don't auto-update. Run `/plugin marketplace update youtrack-task` then `/plugin update youtrack-task@youtrack-task`, restart Claude Code, and check the version under `/plugin`. Enable *Auto-update* for the marketplace in `/plugin` → Marketplaces to stop it recurring. If it persists, name the language in your input ("auf Deutsch"): an explicit instruction always wins. |

## 💬 claude.ai

The bundled `.mcp.json` takes its URL and token from environment variables, which
claude.ai does not have. Connect YouTrack there as a connector instead. The skill
finds the YouTrack tools through any connector. Steps that need a git checkout
(branches, tests, pull requests) belong in Claude Code.

| Symptom | Fix |
|---------|-----|
| The plugin stays on *Finish setup* although the YouTrack connector is connected, and trying again says the connector already exists | You can ignore the hint: enable the connector in the chat and use the skill. The likely cause is the placeholder `${YOUTRACK_MCP_URL}` in `.mcp.json`, which never matches the URL of your connector. |
| "Server URL doesn't match expected format" when connecting YouTrack | The YouTrack connector in the directory accepts only `*.youtrack.cloud` addresses. For a self-hosted server use *Add custom connector* with `https://<your-host>/mcp`. The server must be reachable from the internet. |
| The custom connector cannot sign in with OAuth | In YouTrack open *Administration → Access Management → OAuth Clients* and turn on *Allow automatic OAuth client registration via CIMD* (YouTrack 2026.2 or newer). Or register an OAuth client by hand and enter its ID and secret in the connector. See the [JetBrains guide](https://www.jetbrains.com/help/youtrack/server/model-context-protocol-server.html). |

## 🌿 Pickup

| Symptom | Fix |
|---------|-----|
| The flow stops after the plan and nothing is implemented | By design: implementing needs the `--implement` flag (`/youtrack-task ‹ID› --implement`; on an existing worktree it continues from the plan comment on the issue). There is no go-ahead question. |
| "Shall I continue with `<ID>`?" before the pickup although `confirm_branch_name = false` | There is no such question. If an ID does not exist (typo in the project key, say) the skill stops, names the ID and the likely intended one, and you run it again with the right ID. Anything else that asks before the pickup is a bug: report it with the transcript. |
| Asked every time whether the branch name is OK | Set `confirm_branch_name = false` in the config, or pass `--no-confirm-branch` for one run. `--confirm-branch` asks again when the config says no. Still asked with `false` set? Check that the transcript shows `scripts/read-config` running first, and that the key sits at the top level of the file, not under a `[table]`. |
| Branch name too long | Slugs are capped; if it's still awkward, rename with `git branch -m`. |
| `ERROR=cannot-resolve-base` from the workspace step | Neither `origin/<base>` nor a local `<base>` branch exists (typically a typo in `--base`, or a repo with no remote default branch). Fix the name or create/fetch the branch and run again. Before 0.16.2 the branch silently started at the current HEAD instead. |
| State change skipped with a warning | The skill couldn't identify the state field from the project schema. Set `in_progress_state` / `testing_state` / `done_state` in the config to match your project's field values. |

## 📝 Issues and comments

| Symptom | Fix |
|---------|-----|
| `comment` / `testing` / `done` picked the wrong issue | A leading token that looks like an issue ID (`PROJ-12`, `P2X-5`) is taken as the issue; anything else is text and the issue comes from the branch name (its first ID match). Pass the ID explicitly when the branch name has several. |
| New issue assigned to you instead of the requested user | The `--assignee` login / email wasn't found in YouTrack, so `new` fell back to the token's owner (flagged at the confirm step). Check the exact login under YouTrack → Users. |
| New issue created unassigned | The project has no `Assignee` field, or setting it failed (e.g. the user isn't allowed as assignee in that project). The report says which; assign it in YouTrack. |
| Issue created in conversation (not via `new`) ended up unassigned or English | The plugin's `create_issue` hook now rejects a call without an Assignee and tells Claude to retry with you as assignee (needs `jq` on your `PATH`; Claude Code only). Update the plugin and restart if you still see it. |

## 🚀 Pull requests and review

| Symptom | Fix |
|---------|-----|
| Asked every time "push and open a PR?" by `pr` | Set `confirm_pr = false` in the config, or pass `--no-confirm-pr` for one run. `--confirm-pr` asks again when the config says `false`. The review gate and the other `pr` checks are not affected. |
| `pr` refuses with `FAILED` / asks for a review | The review gate is mandatory before a push: the stamped `PASS` must match the current HEAD, so any commit after the review (or uncommitted changes) makes it `STALE` and `pr` reviews again. Open findings (`FAILED`) must be fixed first. To push without a review on purpose use `--no-review`; the PR is then labelled *Review: skipped*. |
| The review gate says `cannot resolve the refspec source '2>'` (or `'>file'`) | Fixed in 0.22.1: shell redirections were read as refspecs. Update the plugin and restart Claude Code. |
| A push or `gh pr create` is blocked with "Blocked by the youtrack-task review gate" | `review_gate_hook = "on"` is set and the exact commit has no review stamp. Run `/youtrack-task pr` (it reviews, then pushes), or waive on purpose with `/youtrack-task pr --no-review`, or set `review_gate_hook = "off"`. |

## 🌲 Worktrees

| Symptom | Fix |
|---------|-----|
| "cannot checkout `<branch>` — already checked out at `.worktrees/…`" | The branch lives in a worktree. `/youtrack-task worktree take <ID>` frees it and switches you to it; or just `cd` into that worktree. |
| `KEPT_CURRENT=…` or `ERROR=that-is-the-current-worktree` | The command was run inside that worktree, which is never removed from under your shell. Run `/youtrack-task worktree prune` (or `remove <ID>`) from the main checkout. |
| Worktrees piling up | `/youtrack-task pr` clears merged ones automatically; `/youtrack-task worktree prune` sweeps on demand. |

## 🤖 Batch (`all`)

| Symptom | Fix |
|---------|-----|
| `all` finds nothing although the repo's project has open tickets | Fixed in 0.16.1: without IDs, `all` now limits `batch_query` to this repo's project (before, other projects' tickets filled the first 20 results), reads every result page, and treats a project's initial state (e.g. `Submitted`) like `Open`. Update the plugin and restart Claude Code. A `batch_query` with its own `project:` clause is used as written. |
| `all` says no issue is ready | Every candidate failed triage; the table names the reason per issue (tag in `batch_skip_tags`, no acceptance criteria, open questions, architectural size, unresolved dependency). Fix the issue, drop the tag, or run `/youtrack-task <ID>` interactively. |
| Issues are `deferred` with `batch_max_issues (N)` | One run takes at most `N` issues. Run the `/youtrack-task all <IDs>` command printed under the table when this run is done, or raise `batch_max_issues` in the config (the default `10` is unmeasured; a higher value fills the session faster). See [Limit per run](batch.md#-limit-per-run). |
| `all` stops at once and names `batch_max_issues` | The value in `config.toml` is not an integer of 1 or more. Fix or remove the line; there is no "unlimited" value. |
| A chain stopped: dependent issues are reported *blocked* | Their prerequisite was not merged; the report names it. If it has a PR: clear what stopped it, merge the PR, then run `all --auto-merge` again. If it has no PR and is *In Progress*, a plain rerun skips it. Answer its question in a comment, then either finish it with `/youtrack-task <ID> --implement` and `/youtrack-task pr`, merge, and rerun; or run `all <IDs> --decide --auto-merge`, naming it and the issues that wait for it. See [Dependency chains](batch.md#-dependency-chains). |
| Dependent issues stay *blocked* and nothing is ordered | Ordering needs `--auto-merge`, subagent support and the bundled `scripts/`. Only YouTrack's *Depend* link counts. |
| A prerequisite is finished but its dependents are still *blocked* | It counts when the issue is resolved, or it is in *Testing* and a merged PR into the default branch has its ID in the branch name. *Testing* alone does not count, and neither does an old merged PR of a reopened issue. |
| Issues are *blocked* by a dependency cycle | Their *Depend* links form a loop. Remove one link in YouTrack and run again. |
| An issue is *needs-human* after a failed `git fetch` or workspace setup | The queue never works on a stale branch: a fetch is retried once. Other issues go on. Check access to `origin`, or the reason in the report (for example a leftover worktree path). The issue may already be *In Progress*: continue it as in the row about a stopped chain. |
| `all --auto-merge` waits on checks | The queue waits at most 30 minutes per wait for the required checks, one PR at a time; other issues keep being worked. A pending check after that makes the issue *needs-human* and the PR stays open. |
| A PR stays open with *no required checks — merge manually* | The run merges only with at least one required check. Add one in the branch protection, or merge the PR yourself. |
| A worker reports `BLOCKED` / `ESCALATE` | It hit ambiguity or architectural scope and stopped on purpose; its question is posted on the issue. Answer it in a comment and run `all <ID> --decide` (the existing worktree is resumed; a plain rerun skips the issue, because it is *In Progress*), or take the issue interactively. |
| `all --decide` is refused | It needs an independent review and a separate decider: drop `--no-review`, set `review_before_pr = always`, and use the plugin, not the skill-only package. |
| A PR stays open as *decision not checked by you* | `--decide --auto-merge` only merges when no agent made a critical decision unchecked. Read *Autonomous decisions* in the PR, then merge it yourself. |
| `all --decide` still skips an issue | It needs a decision nobody may take (servers, secrets, data), its goal is unclear, it does not fit one branch, or it has a `batch_skip_tags` tag. The table names the reason. |
| `all` unavailable when installed as a skill only (e.g. the marketplace ZIP) | The `ticket-worker` / `ticket-reviewer` agents and the guard hook ship with the **plugin**. Without them `all` falls back to sequential work in the main session with a weaker, same-session review. |

## 🛡️ Hooks

| Symptom | Fix |
|---------|-----|
| A reviewer command is rejected by the hook (e.g. a Gradle task) | The reviewer is read-only and runs an allowlist. Gradle is allowed for check tasks by exact name only (`test`, `check`, `lint`, `detekt`, `ktlintCheck`, `spotlessCheck`, `lint(Debug\|Release\|Vital\|VitalRelease)`, `test<Variant>UnitTest`, optionally with a `:module:` path) and the options `--no-daemon`, `--offline`, `--tests <pattern>`, `-x <task>` and a few logging flags. Build, publish and clean tasks, `-D` / `-P`, `-I` / `-b` / `-c`, and globs in option values are denied. Task abbreviations such as `lintF` are denied on purpose (Gradle would expand them to `lintFix`). Needs plugin 0.15.4 or newer. |
| The review ends `BLOCKED` / the reviewer reports `blocked-by-guard`, or says build, lint or CI could not be checked | The reviewer needed a command that is not on its allowlist (for example `swift build` with flags, a `ddev` wrapper, a project script). That is missing proof, not a code finding, so no fix round is spent. Allow the exact command: add it to `.youtrack-task/reviewer-commands` in the repo (merge it into the base branch first, a branch cannot allow itself) or to `reviewer_commands` in your config, then run the review again. Or waive on purpose with `pr --no-review`. Details: [Letting the reviewer run more](configuration.md#letting-the-reviewer-run-more). |
| A worker command or file write is rejected by the hook | Working as intended: workers never push or merge, use no network tools and write only inside their worktree; the main session pushes after review. Needs `jq`; if you see no guard at all, check that the plugin (not just the skill) is installed and up to date. |
| The chat switches to English in an `all` run or after a compaction | Fixed in 0.21.1. Before, only the primary flow printed `→ Chat language:`, so `all` depended on the model's habit, and the English compaction summary pulled short replies to English. Now every invocation prints the line, and a `SessionStart` hook (`hooks/remind-chat-language`) reminds the agent after a compaction. Limit: text that claude-mem itself writes is not under the plugin's control; the agent is told to relay it in the chat language. |

## 🧩 Other agents

| Symptom | Fix |
|---------|-----|
| Skill runs in Cursor / Copilot but no YouTrack tools are found | Add the YouTrack MCP server to that agent's MCP settings (see [Other agents](./other-agents.md)); the skill matches tool names by base name, so any prefix works. |
