#!/usr/bin/env bash
# Cases for skills/youtrack-task/scripts/queue-state.
# Usage: tests/queue-state.sh [path-to-script]
# Works in throwaway repositories. Set BASH_BIN to try another bash.
set -u
script=${1:-$(cd "$(dirname "$0")/.." && pwd)/skills/youtrack-task/scripts/queue-state}
tmp=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
fail=0

ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; printf '%s\n' "$out" | sed 's/^/     | /'; fail=1; }
run() { out=$(cd "$dir" && printf '%s\n' "$in" | "${BASH_BIN:-bash}" "$script" "$@" 2>&1); rc=$?; }
check() { # $1 = label ; $2 = expected exit code ; $3 = expected output
  if [ "$rc" = "$2" ] && [ "$out" = "$3" ]; then ok "$1"; else bad "$1 (rc=$rc)"; fi
}
value() { printf '%s\n' "$out" | sed -n "s/^$1=//p"; }
assert() { # $1 = label ; rest = command
  local label=$1; shift
  if "$@"; then ok "$label"; else bad "$label"; fi
}
runs() { find "$repo/.git/youtrack-task" -type f 2>/dev/null | wc -l | tr -d ' '; }

repo=$tmp/repo
git init -q -b main "$repo"
git -C "$repo" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m init
git -C "$repo" worktree add -q "$tmp/linked" -b side
mkdir "$repo/sub"
dir=$repo

in=''
run list
check "no run yet: list prints nothing" 0 ''

# --- new ------------------------------------------------------------------------
first_input='settings MERGE=on DECIDE=ask max=3
satisfied P-1
input P-2 P-1
input P-3 P-2
input P-4
input P-5
dropped P-4
blocked P-5'
in=$first_input
run new
first=$(value RUN)
file=$(value FILE)
assert "new: exit 0 with RUN= and FILE=" test "$rc:${first:+run}" = 0:run
assert "new: file is in the absolute git common dir" test "$file" = "$repo/.git/youtrack-task/queue/$first"

in=''
run show --run "$first"
assert "show: first line is the start time" \
  grep -qE '^start [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$' <<< "$(head -1 <<< "$out")"
assert "show: the given lines follow" test "$(tail -n +2 <<< "$out")" = "$first_input"

# --- two runs stay separate -----------------------------------------------------
sleep 1
in='settings MERGE=on DECIDE=off max=1
input Q_2-7'
run new
second=$(value RUN)
assert "second run has its own id" test -n "$second" -a "$second" != "$first"

in=''
run add --run "$first" started P-2
check "add: appends and is silent about success" 0 ''
run add --run "$first" pr P-2 17
run add --run "$first" merged P-2
run add --run "$first" blocked P-3
run add --run "$first" failed P-3
run show --run "$first"
assert "add: lines are appended in order" test "$(tail -5 <<< "$out")" = 'started P-2
pr P-2 17
merged P-2
blocked P-3
failed P-3'
run show --run "$second"
assert "the other run's file is untouched" test "$(tail -n +2 <<< "$out")" = 'settings MERGE=on DECIDE=off max=1
input Q_2-7'

run list
check "list: newest first, confirmed IDs; a later block keeps the ID" 0 "RUN=$second CONFIRMED=Q_2-7
RUN=$first CONFIRMED=P-2,P-3"

# --- linked worktree and subdirectory -------------------------------------------
for dir in "$tmp/linked" "$repo/sub"; do
  run add --run "$first" started P-3
  assert "add from ${dir##*/}" test "$rc" = 0
  run show --run "$first"
  assert "show from ${dir##*/}" test "$(tail -1 <<< "$out")" = 'started P-3'
done
dir=$tmp/linked
in='settings MERGE=on DECIDE=auto max=2
input P-9'
run new
assert "new from a linked worktree writes to the common dir" \
  test "$(value FILE)" = "$repo/.git/youtrack-task/queue/$(value RUN)"
dir=$repo

# --- rejected input -------------------------------------------------------------
before=$(runs)
reject_new() { # $1 = label ; $2 = stdin ; $3 = expected output
  in=$2
  run new
  check "new rejects $1" 2 "$3"
}
settings='settings MERGE=on DECIDE=off max=1'
reject_new "a bad issue ID" "$settings
input p-1" 'ERROR=bad-id: p-1'
reject_new "an unknown kind" "$settings
input P-1
skipped P-1" 'ERROR=unknown-kind: skipped'
reject_new "a start line" "start now
$settings
input P-1" 'ERROR=unknown-kind: start'
reject_new "missing settings" 'input P-1' 'ERROR=missing-settings'
reject_new "two settings lines" "$settings
$settings
input P-1" 'ERROR=duplicate-settings'
reject_new "bad settings" 'settings MERGE=on DECIDE=maybe max=1
input P-1' 'ERROR=bad-settings'
reject_new "no input line" "$settings" 'ERROR=missing-input'
assert "rejected input creates no file" test "$(runs)" = "$before"

in=''
run show --run "$first"
kept=$out
reject_add() { # $1 = label ; $2 = expected output ; rest = arguments
  local label=$1 expected=$2; shift 2
  run add "$@"
  check "add rejects $label" 2 "$expected"
}
reject_add "an unknown kind" 'ERROR=unknown-kind: done' --run "$first" 'done' P-1
reject_add "a second settings line" 'ERROR=unknown-kind: settings' --run "$first" settings MERGE=on
reject_add "a bad issue ID" 'ERROR=bad-id: P-' --run "$first" merged P-
reject_add "an ID with a newline" 'ERROR=bad-id: P-1
merged P-2' --run "$first" merged 'P-1
merged P-2'
reject_add "a bad PR number" 'ERROR=bad-number: x' --run "$first" pr P-1 x
reject_add "a missing argument" 'ERROR=bad-arguments: merged' --run "$first" merged
reject_add "a surplus argument" 'ERROR=bad-arguments: failed' --run "$first" failed P-1 P-2
reject_add "an unknown run" 'ERROR=unknown-run: 20000101T000000Z-abcdef' --run 20000101T000000Z-abcdef merged P-1
reject_add "a path as run id" 'ERROR=unknown-run: ../../config' --run ../../config merged P-1
reject_add "no --run" 'ERROR=missing-value: --run' merged P-1
run show --run "$first"
assert "rejected add leaves the file unchanged" test "$out" = "$kept"

run show --run nope
check "show rejects an unknown run" 2 'ERROR=unknown-run: nope'
run frobnicate
check "unknown command" 2 'ERROR=unknown-command: frobnicate'
dir=$tmp
run list
check "outside a repository" 2 'ERROR=not-in-git-repo'

[ "$fail" = 0 ] && echo "ALL OK" || echo "FAILURES"
exit "$fail"
