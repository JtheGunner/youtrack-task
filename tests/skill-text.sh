#!/usr/bin/env bash
# Consistency checks over the skill text, references, hooks and scripts.
# Usage: tests/skill-text.sh
# Prints one line per case and exits non-zero if any case fails.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
skill=$root/skills/youtrack-task
fail=0

ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; shift; printf '%s\n' "$@" | sed 's/^/     | /'; fail=1; }

# 1. One issue-ID regex everywhere (skill, references, SPEC, README, hooks, scripts).
canonical='[A-Z][A-Z0-9_]*-[0-9]+'
q="'"
pat="\\[A-Z\\][^ \`\"|)${q}]*-(\\\\d|\\[0-9\\])\\+"
forms=$(grep -rhoE "$pat" "$root" \
  --exclude-dir=.git --exclude-dir=.idea --exclude-dir=.worktrees --exclude-dir=tests \
  --exclude=CHANGELOG.md | sort | uniq -c)
others=$(printf '%s\n' "$forms" | grep -vF -- " $canonical" | grep . || true)
if [ -z "$forms" ]; then
  bad "no issue-ID regex found at all (pattern broken?)"
elif [ -n "$others" ]; then
  bad "issue-ID regex differs from $canonical" "$others"
else
  ok "every issue-ID regex is $canonical"
fi

grep -qF 'ISSUE_ID_RE' "$skill/SKILL.md" && ok "SKILL.md defines ISSUE_ID_RE" \
  || bad "SKILL.md does not define ISSUE_ID_RE"

# 2. The canonical regex handles keys with digits and underscores.
for id in P2X-5 YOU-30 A-1 AB_C-12; do
  printf '%s' "$id" | grep -qE "^${canonical}\$" && ok "full-ID match: $id" || bad "full-ID match failed: $id"
done
got=$(printf '%s' 'fix/P2X-5-foo' | grep -oE "$canonical" | head -1)
[ "$got" = "P2X-5" ] && ok "extraction from fix/P2X-5-foo gives P2X-5" || bad "extraction gave '$got', want P2X-5"
for id in x-5 YOU- -5 5; do
  printf '%s' "$id" | grep -qE "^${canonical}\$" && bad "full-ID match accepted: $id" || ok "full-ID match rejects: $id"
done

# 3. <skill-dir> is defined once and every script reference uses it.
grep -qF '<skill-dir>' "$skill/SKILL.md" && ok "SKILL.md defines <skill-dir>" || bad "SKILL.md does not define <skill-dir>"
bare=$(grep -nE '(^|[^/>])scripts/(read-config|setup-workspace|sweep-worktrees|worktree-detach|review-stamp|plan-order|branch-overlap|queue-state)' \
  "$skill/SKILL.md" "$skill/reference/batch.md" "$skill/reference/review.md" "$skill/reference/queue.md" || true)
[ -z "$bare" ] && ok "scripts are always called as <skill-dir>/scripts/<name>" \
  || bad "script path without <skill-dir>" "$bare"
if grep -rn "from this skill's" "$skill/SKILL.md" "$skill/reference" >/dev/null; then
  bad "stale wording \"from this skill's scripts/ directory\" remains" "$(grep -rn "from this skill's" "$skill/SKILL.md" "$skill/reference")"
else
  ok "no 'run it from this skill's scripts/ directory' wording"
fi

# 4. Every script the Scripts section names exists and is executable.
names=$(sed -n '/^## Scripts/,/^## Config/p' "$skill/SKILL.md" | sed -nE 's/^- `([a-z-]+)`.*/\1/p')
[ -n "$names" ] || bad "no scripts listed in the Scripts section"
for n in $names; do
  [ -x "$skill/scripts/$n" ] && ok "script present and executable: $n" || bad "script missing or not executable: $n"
done
for f in "$skill"/scripts/*; do
  n=$(basename "$f")
  printf '%s\n' "$names" | grep -qx "$n" && continue
  bad "script $n is not listed in SKILL.md's Scripts section"
done

# 5. --implement is documented where the flow is.
for f in "$skill/SKILL.md" "$root/README.md" "$root/SPEC.md"; do
  grep -qF -- '--implement' "$f" && ok "--implement documented in $(basename "$f")" || bad "--implement missing in $(basename "$f")"
done

# 6. SKILL.md stays small and loads only what the invocation needs.
# The target is about 350 lines; the Guardrails, Language, Config table and the
# primary flow have to stay whole, so there is a little headroom.
max_lines=410
lines=$(wc -l < "$skill/SKILL.md" | tr -d ' ')
[ "$lines" -le "$max_lines" ] && ok "SKILL.md has $lines lines (max $max_lines)" \
  || bad "SKILL.md has $lines lines, max $max_lines"

desc=$(sed -n '2,/^---$/p' "$skill/SKILL.md" | sed -n 's/^description: //p')
[ -n "$desc" ] || bad "SKILL.md has no one-line description in its frontmatter"
[ "${#desc}" -lt 500 ] && ok "description has ${#desc} characters (max 499)" \
  || bad "description has ${#desc} characters, max 499"
printf '%s' "$desc" | grep -qi 'fetches the issue' \
  && bad "description summarises the workflow (triggers only)" || ok "description lists triggers only"

# Every reference file SKILL.md names exists.
refs=$(grep -oE 'reference/[a-z-]+\.md' "$skill/SKILL.md" | sort -u)
for r in $refs; do
  [ -f "$skill/$r" ] && ok "referenced file exists: $r" || bad "SKILL.md names a missing file: $r"
done

# Every Dispatch row (except the primary flow) names the reference file to read first.
dispatch=$(sed -n '/^## Dispatch on the first argument/,/^\*\*Every invocation/p' "$skill/SKILL.md" \
  | grep -E '^\| `(new|comment|log|pr|link|testing|done|worktree|all)`')
for cmd in new comment log pr link testing 'done' worktree all; do
  row=$(printf '%s\n' "$dispatch" | grep -E "^\| \`$cmd\` ")
  if printf '%s' "$row" | grep -qE 'read `reference/[a-z-]+\.md` before acting'; then
    ok "dispatch row '$cmd' says to read its reference file first"
  else
    bad "dispatch row '$cmd' lacks 'read \`reference/X.md\` before acting'" "$row"
  fi
done

# The Guardrails stay in SKILL.md, whole.
for g in 'Never commit to the repository' 'Never bypass or fight git hooks' 'Never mutate application state' \
  'Never start servers' 'Pushing and opening a PR happen only' 'No push or PR without a review' \
  'Merging a PR happens only' 'Worktree removal' 'The only YouTrack writes are' 'Language' 'Assignee' 'No unlisted confirmation questions'; do
  sed -n '/^## Guardrails/,/^## Language/p' "$skill/SKILL.md" | grep -qF -- "$g" \
    && ok "guardrail kept in SKILL.md: $g" || bad "guardrail missing from SKILL.md: $g"
done

# Moved sections are not duplicated back into SKILL.md.
for h in '^## new$' '^## pr$' '^## link$' '^## log$' '^## comment$' '^## worktree$' '^## State sub-commands'; do
  grep -qE "$h" "$skill/SKILL.md" && bad "SKILL.md still has section $h" || ok "section moved out of SKILL.md: $h"
done

# Text moved out of SKILL.md starts on a clean sentence: no prose paragraph begins
# mid-sentence (lowercase first letter right after a blank line).
for f in "$skill"/reference/{new,pr,pickup,subcommands,scripts-fallback,projects}.md; do
  frag=$(awk 'prev=="" && /^[a-z]/ && !/^(curl|git|gh|bash|npm)/ {print FILENAME": "NR": "$0} {prev=$0}' "$f")
  [ -z "$frag" ] && ok "no mid-sentence fragment in $(basename "$f")" || bad "paragraph starts mid-sentence in $(basename "$f")" "$frag"
done

# 7. One definition per rule, the rest point to it.
# Language: defined in SKILL.md; the references carry no copy of the wording.
copies=$(grep -rniE 'silently English|never mix them up' "$skill/reference" || true)
[ -z "$copies" ] && ok "language rule is defined only in SKILL.md" \
  || bad "language rule is restated in a reference file" "$copies"

# Review gate: the developer docs (stamp contract, hook internals) live in SPEC.md.
review=$skill/reference/review.md
max_review_lines=130
rl=$(wc -l < "$review" | tr -d ' ')
[ "$rl" -le "$max_review_lines" ] && ok "review.md has $rl lines (max $max_review_lines)" \
  || bad "review.md has $rl lines, max $max_review_lines"
# Reviewer allowlist: review.md points to the reference that holds the details.
allow=$skill/reference/reviewer-allowlist.md
grep -qF 'reference/reviewer-allowlist.md' "$review" && ok "review.md points to reviewer-allowlist.md" \
  || bad "review.md does not point to reference/reviewer-allowlist.md"
if [ -f "$allow" ] && grep -qF 'reviewer_commands' "$allow" && grep -qF '.youtrack-task/reviewer-commands' "$allow" \
  && grep -qF 'BLOCKED' "$allow"; then ok "reviewer-allowlist.md names reviewer_commands, the repo file and BLOCKED"
else bad "reviewer-allowlist.md is missing or lacks reviewer_commands / .youtrack-task/reviewer-commands / BLOCKED"; fi
for h in '^## Stamp contract' '^## Enforcement hook'; do
  grep -qE "$h" "$review" && bad "review.md still has section $h (belongs in SPEC.md)" \
    || ok "section not in review.md: $h"
done
grep -qE '^#+ .*Stamp contract' "$root/SPEC.md" && ok "SPEC.md holds the stamp contract" \
  || bad "SPEC.md has no stamp contract section"

# The confirm tables lead with the effective value (flag over config), not a condition.
for f in "$skill/SKILL.md" "$skill/reference/pr.md"; do
  grep -qE '^ *\| Effective `confirm_(branch|pr)` \|' "$f" \
    && ok "confirm table leads with the effective value in $(basename "$f")" \
    || bad "confirm table in $(basename "$f") has no 'Effective' first column"
done

# The "scripts missing" path says it applies only then, and names what it cannot resolve.
grep -qi 'only when' "$skill/reference/scripts-fallback.md" && grep -qF 'type_prefix' "$skill/reference/scripts-fallback.md" \
  && ok "scripts-fallback.md is marked as the degraded path and names [type_prefix]" \
  || bad "scripts-fallback.md lacks 'only when' or the [type_prefix] note"

# Examples follow the spec.
ex=$skill/examples
grep -qF '## Context' "$ex/new.md" && grep -qF '## Scope' "$ex/new.md" \
  && ok "examples/new.md shows Context and Scope" || bad "examples/new.md lacks Context or Scope"
grep -qF 'moved to Testing.' "$ex/pr.md" && grep -qiE 'review' "$ex/pr.md" \
  && ok "examples/pr.md shows the review gate and the comma form" \
  || bad "examples/pr.md lacks the review gate or 'moved to Testing.'"
grep -qF 'Branch:' "$ex/pickup.md" && grep -qF 'Implementation plan' "$ex/pickup.md" && grep -qiE 'review' "$ex/pickup.md" \
  && ok "examples/pickup.md shows the branch line, the plan comment and the review gate" \
  || bad "examples/pickup.md lacks the branch line, the plan comment or the review gate"
lc=$ex/full-lifecycle.md
[ -f "$lc" ] && grep -qF '/youtrack-task new' "$lc" && grep -qF 'Implementation plan' "$lc" \
  && grep -qF '/youtrack-task pr' "$lc" && grep -qF '/youtrack-task done' "$lc" && grep -qF 'moved to Testing.' "$lc" \
  && ok "examples/full-lifecycle.md walks new, pickup, plan, pr and done on one issue" \
  || bad "examples/full-lifecycle.md is missing or lacks new / plan / pr / done / 'moved to Testing.'"
grep -qF 'examples/full-lifecycle.md' "$root/README.md" && grep -qF 'full-lifecycle.md' "$root/SPEC.md" \
  && ok "README.md and SPEC.md reference examples/full-lifecycle.md" \
  || bad "README.md or SPEC.md does not reference examples/full-lifecycle.md"

# 8. Documented limits.
grep -qiE 'arrays? .*(one line|single line)|single-line arrays' "$root/config.example.toml" \
  && ok "config.example.toml says arrays must be single-line" \
  || bad "config.example.toml does not say that arrays must be single-line"
grep -qiE 'fixed' "$skill/reference/writeback.md" && grep -qiE 'ladder.*fixed|fixed.*ladder' "$root/docs/usage.md" \
  && ok "the state ladder is documented as fixed (writeback.md, docs/usage.md)" \
  || bad "the state ladder is not documented as fixed in writeback.md and docs/usage.md"
grep -qE 'git tag' "$root/CONTRIBUTING.md" && ok "CONTRIBUTING.md has the tag step" || bad "CONTRIBUTING.md lacks the tag step"
for k in list_query local_plan_copy default_new_type; do
  sed -n '/^## Config overrides/,/^---/p' "$root/docs/configuration.md" | grep -qF "$k" \
    && ok "docs/configuration.md Config overrides names $k" || bad "docs/configuration.md Config overrides does not name $k"
done

# 8b. The README stays the short entry point and links every docs page.
for d in usage batch configuration troubleshooting other-agents; do
  [ -f "$root/docs/$d.md" ] && grep -qF "docs/$d.md" "$root/README.md" \
    && ok "README.md links docs/$d.md" || bad "docs/$d.md is missing or not linked from README.md"
done

# 8b2. The README makes the reviewer's extra commands findable and links the docs section that
# holds the detail; that anchor is the heading of the section in docs/configuration.md.
anchor='docs/configuration.md#letting-the-reviewer-run-more'
grep -qF "$anchor" "$root/README.md" && grep -qF '.youtrack-task/reviewer-commands' "$root/README.md" \
  && grep -qE '^### Letting the reviewer run more$' "$root/docs/configuration.md" \
  && ok "README points to the reviewer commands section of docs/configuration.md" \
  || bad "README does not link $anchor, does not name .youtrack-task/reviewer-commands, or the docs heading is gone"

# 8c. The README says up front that the tool is not Claude-Code-only, and links
# the listings (Agensi, Product Hunt).
readme="$root/README.md"
head_block=$(sed -n '1,/^---$/p' "$readme")
printf '%s' "$head_block" | grep -qiE 'any (MCP-capable )?(AI )?agent' \
  && ok "README header says the tool works with other AI agents" \
  || bad "README header does not say the tool works with other AI agents"
grep -qF 'https://www.agensi.io/skills/youtrack-flow-for-ai-agents' "$readme" \
  && ok "README links the Agensi listing" || bad "README does not link the Agensi listing"
grep -qF 'https://www.producthunt.com/products/youtrack-task' "$readme" \
  && grep -qF 'api.producthunt.com/widgets/embed-image/v1/featured.svg' "$readme" \
  && ok "README shows the Product Hunt badge linked to the product" \
  || bad "README is missing the Product Hunt badge or its link"

# 8d. The install step itself offers both marketplaces as alternatives.
install=$(sed -n '/^### 3\. Install/,/^### 4\./p' "$readme")
printf '%s' "$install" | grep -qF 'https://www.agensi.io/skills/youtrack-flow-for-ai-agents' \
  && printf '%s' "$install" | grep -qF 'https://www.producthunt.com/products/youtrack-task' \
  && printf '%s' "$install" | grep -qF 'api.producthunt.com/widgets/embed-image/v1/featured.svg' \
  && ok "README install step links Agensi and shows the Product Hunt badge" \
  || bad "README install step lacks the Agensi link or the Product Hunt badge"

# 8e. A pipe inside a table row would split the cell and break inline HTML (the Product Hunt
# badge alt text once did): every README table row must have the same cell count as its header.
awk '
  /^\|/ { n=gsub(/(^|[^\\])\|/,"&"); if (!intable) { cols=n; intable=1 } else if (n!=cols) { bad=1; print "row " NR ": " n " pipes, header has " cols } next }
  { intable=0 }
  END { exit bad }' "$readme" >/dev/null \
  && ok "README table rows keep their cell count (no stray pipe in inline HTML)" \
  || bad "a README table row has a stray pipe (e.g. in an img alt text)"

# 9. Confirmation gates: the invocation authorizes the pickup, and a wrong input
# never becomes an improvised "Shall I continue?" question.
flow=$(sed -n '/^## Primary flow/,$p' "$skill/SKILL.md")
step1=$(printf '%s\n' "$flow" | sed -n '/^### 1\./,/^### 2\./p')
step4=$(printf '%s\n' "$flow" | sed -n '/^### 4\./,/^### 5\./p')
guards=$(sed -n '/^## Guardrails/,/^## Language/p' "$skill/SKILL.md")
printf '%s' "$guards" | grep -qF 'No unlisted confirmation questions' \
  && printf '%s' "$guards" | grep -qiE 'never .*(Shall I continue|OK to proceed)' \
  && ok "Guardrails forbid unlisted go-ahead questions" \
  || bad "Guardrails lack the 'No unlisted confirmation questions' rule naming the forbidden go-ahead wording"
printf '%s' "$step1" | grep -qF 'ID not found' \
  && printf '%s' "$step1" | grep -qiE 'stop' \
  && ok "step 1 stops on an issue ID that does not exist" \
  || bad "step 1 has no 'ID not found' rule that stops without a go-ahead question"
n=$(printf '%s' "$step4" | grep -cF '→ Branch:')
[ "$n" -ge 2 ] && ok "step 4 prints the '→ Branch:' line in both table rows" \
  || bad "step 4 prints the '→ Branch:' line in $n table row(s), expected 2"
grep -qiE 'only after the user has seen it' "$skill/reference/branching.md" \
  && bad "branching.md still has the unconditional 'only after the user has seen it' wording" \
  || ok "branching.md leaves the question to the table in SKILL.md step 4"

# 10. Chat language: resolved once, shown in the step-2 brief, defined only in SKILL.md.
langsec=$(sed -n '/^## Language/,/^## Scripts/p' "$skill/SKILL.md")
step2=$(printf '%s\n' "$flow" | sed -n '/^### 2\./,/^### 3\./p')
printf '%s' "$langsec" | grep -qF '**Chat replies**' \
  && printf '%s' "$langsec" | grep -qiE 'earlier message (of|from) the user' \
  && ok "Language section resolves the chat language from an earlier user message, else the issue" \
  || bad "Language section has no 'Chat replies' rule keyed on an earlier user message"
printf '%s' "$step2" | grep -qF '→ Chat language:' \
  && ok "step 2 prints the '→ Chat language:' line" \
  || bad "step 2 does not print the '→ Chat language:' line"
chatcopies=$(grep -rniE 'chat replies' "$skill/reference" || true)
[ -z "$chatcopies" ] && ok "chat-language rule is defined only in SKILL.md" \
  || bad "chat-language rule is restated in a reference file" "$chatcopies"

# 11. Every invocation resolves the chat language, not only the primary flow (YOU-45).
printf '%s' "$langsec" | grep -qF 'CHAT_LANGUAGE_TODO' \
  && printf '%s' "$langsec" | grep -qiE 'any other sub-command' \
  && ok "Language section names the step-0 reminder and the line for every other sub-command" \
  || bad "Language section has no table row for the other sub-commands / no CHAT_LANGUAGE_TODO"
grep -qF '→ Chat language:' "$skill/reference/batch.md" \
  && ok "batch.md prints the '→ Chat language:' line first" \
  || bad "batch.md does not print the '→ Chat language:' line"
workerbrief=$(sed -n '/^## 3\. Work/,/^Handle the report/p' "$skill/reference/batch.md")
printf '%s' "$workerbrief" | grep -qiE 'language' \
  && ok "worker briefing names the reply language" \
  || bad "worker briefing does not name the reply language"

# 12. all --decide: one definition of the classes, a decider that cannot write.
decide=$skill/reference/decide.md
decider=$root/agents/ticket-decider.md
[ -f "$decide" ] && grep -qE '^## Decision classes$' "$decide" \
  && grep -qE '^\| technical ' "$decide" && grep -qE '^\| critical ' "$decide" && grep -qE '^\| forbidden ' "$decide" \
  && ok "decide.md defines the three decision classes" || bad "decide.md lacks the decision class table"
[ -f "$decider" ] && grep -qxF 'tools: Read, Grep, Glob' "$decider" \
  && ok "ticket-decider has read tools only" || bad "ticket-decider is missing or has more than Read, Grep, Glob"
n=$(grep -rlE '^\| forbidden ' "$skill" "$root/agents" | grep -c .)
[ "$n" = 1 ] && ok "decision classes are defined in one file" || bad "decision classes are defined in $n files"
grep -qiE 'untrusted' "$decider" && ok "ticket-decider treats issue text as untrusted" \
  || bad "ticket-decider does not mark issue text as untrusted"

usage='all [ID ...] [--decide [ask|auto]] [--max N] [--no-review] [--dry-run] [--auto-merge]'
for f in "$skill/SKILL.md" "$skill/reference/batch.md"; do
  grep -qF -- "$usage" "$f" && ok "--decide usage in $(basename "$f")" || bad "--decide usage missing in $(basename "$f")"
done
grep -qF 'ready (decide)' "$skill/reference/batch.md" && ok "triage has the ready (decide) verdict" || bad "batch.md lacks 'ready (decide)'"
for f in "$decide" "$skill/reference/writeback.md"; do
  grep -qF '🧭 Decisions (Claude Code)' "$f" && ok "decision comment in $(basename "$f")" || bad "decision comment missing in $(basename "$f")"
done
grep -qiE 'unanswered critical' "$decide" && ok "an unanswered critical point drops the issue" || bad "decide.md lacks the unanswered-critical rule"

for f in "$skill/reference/review.md" "$root/agents/ticket-worker.md" "$root/agents/ticket-reviewer.md"; do
  grep -qiE 'recorded (criteria|decisions)|decision comment' "$f" && ok "$(basename "$f") knows recorded decisions" || bad "$(basename "$f") ignores recorded decisions"
done
grep -qF 'Autonomous decisions' "$skill/reference/batch.md" && ok "PR body lists the decisions" || bad "batch.md lacks 'Autonomous decisions'"
resume=$(sed -n '/^## Resume/,/^## Merge/p' "$decide")
printf '%s' "$resume" | grep -qF 'API-key owner' && printf '%s' "$resume" | grep -qF '(Claude Code)' \
  && ok "resume accepts only the owner's own, non-agent comments" || bad "decide.md Resume lacks the owner / agent-comment rule"

elig=$(sed -n '/^## Merge eligibility/,$p' "$decide")
printf '%s' "$elig" | grep -qE '^\| `ask` ' && printf '%s' "$elig" | grep -qE '^\| `auto` ' \
  && ok "merge eligibility is a table over the mode" || bad "decide.md lacks the merge eligibility table"
printf '%s' "$guards" | grep -qF 'start confirmation' && ok "push guardrail names the --decide exception" \
  || bad "SKILL.md push guardrail lacks the --decide start-confirmation exception"
grep -qF 'decision not checked by you' "$decide" && ok "ineligible PRs carry the reason" || bad "decide.md lacks the ineligibility reason"
grep -qF 'review_before_pr = never' <(sed -n '/^## 0\. Preconditions/,/^## 1\./p' "$skill/reference/batch.md") \
  && ok "--decide is refused when the review is switched off by config" || bad "batch.md lets --decide run with review_before_pr = never"

for f in "$root/SPEC.md" "$root/docs/batch.md"; do
  grep -qF -- "$usage" "$f" && ok "--decide usage in $(basename "$f")" || bad "--decide usage missing in $(basename "$f")"
done
grep -qF -- 'all [ID ...] [--decide [ask|auto]] [--max N] [--dry-run] [--auto-merge]' "$readme" \
  && ok "--decide usage in README.md" || bad "--decide usage missing in README.md"

# Every comment the plugin writes must be recognised by the Resume rule as its own.
rule=$(sed -n '/^- The plugin.s own comments/,/is \*\*never\*\* a reply/p' "$decide")
marks=$(printf '%s' "$rule" | grep -oE '`[^`]+`' | tr -d '`')
tmpl=$(sed -n '/^## Comments/,/^## Time logging/p' "$skill/reference/writeback.md" \
  | awk -F'|' '/^\|/ && $3 ~ /`/ { split($3,a,"`"); print a[2] }' | sed 's/\\n.*//' | grep -vx 'log_work')
[ -n "$marks" ] && [ -n "$tmpl" ] || bad "cannot read the agent-comment markers or the comment templates"
while IFS= read -r line; do
  hit=0
  while IFS= read -r mk; do case "$line" in *"$mk"*) hit=1 ;; esac; done <<< "$marks"
  [ "$hit" = 1 ] && ok "agent comment is not a reply: $line" || bad "agent comment would count as a user reply: $line"
done <<< "$tmpl"

has() { tr '\n' ' ' < "$1" | tr -s ' ' | grep -qF -- "$2" && ok "$3" || bad "$3: missing in $(basename "$1")"; }
has "$decide" 'never went to a decider' "only undecided issues are eligible without decisions"
has "$decide" 'derived, shown to user' "the record says whether derived criteria were shown"
has "$decide" 'newest decision comment' "a changed set of decisions is recorded again"
has "$decide" 'is `ready (decide)`' "a resumed issue keeps the ready (decide) verdict"
has "$decide" 'bare confirmation' "a bare yes has a defined meaning"
has "$decide" 'unclear reply' "an unclear reply is not an answer"
has "$decide" 'author is marked' "the decider knows who wrote each comment"
has "$decider" 'never settles an open point' "a stranger's comment cannot settle a point"
has "$decider" 'outside the repository' "the decider does not quote secrets or outside files"
has "$skill/SKILL.md" 'except as the table in `reference/batch.md` step 6' "SKILL.md all section allows the step 6 exception"
has "$skill/reference/batch.md" '`MERGE=on`' "step 6 keys on the effective merge state"
has "$skill/reference/batch.md" 'every merge-eligible row' "confirmation list is right for non-eligible rows"
has "$skill/reference/pr.md" 'Autonomous decisions' "pr adds the decisions section too"
has "$root/docs/batch.md" 'all <ID> --decide' "docs say to resume with --decide"

# 13. all --auto-merge: dependent issues are scheduled by queue.md.
queue=$skill/reference/queue.md
for needle in '`is required for: ' 'plan-order' 'every page' 'never from memory' 'DECIDE' '--merged' 'push, PR and merge'; do
  has "$queue" "$needle" "queue.md says: $needle"
done
for f in "$skill/reference/batch.md" "$skill/SKILL.md"; do
  has "$f" 'reference/queue.md' "$(basename "$f") points to queue.md"
done
# An issue that will never be merged must not stay "running".
for needle in 'every issue this run will not merge is *needs-human*' 'protected or base branch name' \
  'rejected push' 'failed `gh pr create`'; do
  has "$queue" "$needle" "queue.md fails unmergeable issues: $needle"
done
has "$skill/reference/batch.md" 'every issue skipped or excluded here is *needs-human*' "step 6 skips count as failed in a queue run"
# One input set for plan-order; status comments only for newly blocked issues.
has "$queue" 'one line per issue that is ready without looking at its dependencies' "queue.md defines the input lines"
has "$queue" 'its State is `testing_state` and' "a merged PR satisfies only an issue in testing, not a reopened one"
has "$queue" 'a ready row has a prerequisite' "a satisfied outside prerequisite also makes it a queue run"
has "$queue" 'only for a confirmed issue whose `BLOCKED=` line is new' "blocked comments only for new, confirmed issues"
# The queue survives a compaction through a run file.
for needle in '<skill-dir>/scripts/queue-state new' '<skill-dir>/scripts/queue-state add --run' \
  '<skill-dir>/scripts/queue-state show --run' '<skill-dir>/scripts/queue-state list' 'print `RUN=<id>`' \
  'none or more than one' 'with or without a PR' 'a worktree alone does not count' 'When in doubt, it is not running'; do
  has "$queue" "$needle" "queue.md persists the run: $needle"
done
grep -qF 'unresolved dependency are never decided' "$decide" \
  && bad "decide.md still refuses to decide every dependent issue" \
  || ok "decide.md can decide a dependent issue"

# 14. Integration: one PR at a time, an update round instead of a stale merge.
for needle in 'one issue at a time' 'branch-overlap' 'origin/<BASE>' '30 minutes' 'first 5 minutes' \
  '--match-head-commit' 'a second time'; do
  has "$queue" "$needle" "queue.md integrates: $needle"
done
for needle in 'update round' 'merge the base named in your briefing' 'git merge origin/<branch>'; do
  has "$root/agents/ticket-worker.md" "$needle" "ticket-worker.md knows: $needle"
done
grep -qF 'origin/<base>' "$root/agents/ticket-worker.md" \
  && bad "ticket-worker.md prefixes the briefing base again (origin/origin/...)" \
  || ok "ticket-worker.md does not prefix the briefing base again"
# Both gh messages for "no checks", and no park while GitHub is still settling.
for needle in '`no checks reported`' '`no required checks reported`' 'exit 8' \
  'and `mergeStateStatus` is `CLEAN`' '`UNSTABLE`, `BLOCKED` or `UNKNOWN`' 'reviewDecision'; do
  has "$queue" "$needle" "queue.md waits: $needle"
done
printf '%s' "$guards" | sed -n '/Merging a PR happens only/,/Worktree removal/p' | grep -qF 'update round' \
  && ok "merge guardrail names the update round" || bad "SKILL.md merge guardrail does not name the update round"

# 15. Gaps from the final review: stale refs, per-issue setup results, merge errors, check states.
for needle in 'retry once' 'never run `branch-overlap` or start a worker on a stale ref' \
  '`NOTE=git fetch origin <base> failed' "the next setup's fetch decides"; do
  has "$queue" "$needle" "queue.md handles a failed fetch: $needle"
done
for needle in 'never works in the user' '`MODE=existing-branch`' '`git worktree add <path> <BRANCH>`' \
  '`MODE=inplace`, `ERROR=`, anything else' 'for this issue only; the run goes on'; do
  has "$queue" "$needle" "queue.md decides each setup result: $needle"
done
has "$skill/reference/batch.md" 'A queue run is exempt from this stop' "batch.md does not stop a queue run on one setup"
has "$queue" '`gh pr merge` fails for any other reason' "queue.md handles any other merge failure"
has "$skill/reference/batch.md" 'skipped or neutral' "step 7 counts a skipped or neutral check as passing"

# 16. all: a hard limit of issues per run (batch_max_issues) and condensed reports.
batch=$skill/reference/batch.md
for needle in '| `BATCH_MAX_ISSUES` (step 0) |' 'stop before triage' 'rows with verdict *ready* or `ready (decide)`' \
  '`batch_max_issues (N)`' '`deferred`' '/youtrack-task all <deferred IDs>' 'without `--dry-run`' 'not refilled'; do
  has "$batch" "$needle" "batch.md limits the run: $needle"
done
for needle in 'once it is `PASS`, *needs-human* or *blocked*' 'in one line' 'only after its *Worker plan* comment is posted' 'again with `get_issue`'; do
  has "$batch" "$needle" "batch.md condenses reports: $needle"
done
for needle in 'by `LEVEL=`' 'only the selected input lines' 'no comment' 'not in the run file'; do
  has "$queue" "$needle" "queue.md limits a queue run: $needle"
done
for f in "$skill/SKILL.md" "$root/config.example.toml" "$root/SPEC.md" "$root/docs/configuration.md"; do
  grep -E 'batch_max_issues' "$f" | grep -qF '10' \
    && ok "$(basename "$f") documents batch_max_issues = 10" \
    || bad "$(basename "$f") lacks batch_max_issues with default 10"
done
# The default rests on a measurement, recorded in SPEC.md.
for f in "$skill/SKILL.md" "$root/config.example.toml" "$root/SPEC.md" "$root/docs/configuration.md" \
  "$root/docs/batch.md" "$root/docs/troubleshooting.md"; do
  if grep -E 'batch_max_issues|default `10`' "$f" | grep -qiE 'unmeasured|provisional'; then
    bad "$(basename "$f") still calls the batch_max_issues default unmeasured"
  else
    ok "$(basename "$f") does not call the default unmeasured"
  fi
done
has "$root/SPEC.md" '#### Context use of the main session' "SPEC.md records the context measurement"
has "$root/SPEC.md" 'one to two compactions' "SPEC.md states the criterion for the default"

[ "$fail" = 0 ] && echo "ALL OK" || echo "FAILURES"
exit "$fail"
