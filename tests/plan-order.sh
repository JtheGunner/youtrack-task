#!/usr/bin/env bash
# Cases for skills/youtrack-task/scripts/plan-order.
# Usage: tests/plan-order.sh [path-to-script]
# The script only reads stdin and arguments. Set BASH_BIN to try another bash.
set -u
script=${1:-$(cd "$(dirname "$0")/.." && pwd)/skills/youtrack-task/scripts/plan-order}
fail=0

run() { out=$(printf '%s\n' "$in" | "${BASH_BIN:-bash}" "$script" "$@" 2>&1); rc=$?; }
check() { # $1 = label ; $2 = expected exit code ; $3 = expected output
  if [ "$rc" = "$2" ] && [ "$out" = "$3" ]; then echo "ok   $1"; else
    echo "FAIL $1 (rc=$rc)"; printf '%s\n' "$out" | sed 's/^/     | /'; fail=1
  fi
}

# --- 1. chain with fan-out ------------------------------------------------------
in='T-9
T-10 T-9
T-11 T-9
T-12 T-10 T-11'

run
check "chain: levels, only the root is ready" 0 'EDGES=4
LEVEL=1 T-9
LEVEL=2 T-10 T-11
LEVEL=3 T-12
READY=T-9
WAITING=T-10 T-9
WAITING=T-11 T-9
WAITING=T-12 T-10 T-11'

run --running T-9
check "running root: nothing ready" 0 'EDGES=4
LEVEL=1 T-9
LEVEL=2 T-10 T-11
LEVEL=3 T-12
WAITING=T-10 T-9
WAITING=T-11 T-9
WAITING=T-12 T-10 T-11'

run --merged T-9
check "merged root: both dependents ready" 0 'EDGES=4
LEVEL=1 T-10 T-11
LEVEL=2 T-12
READY=T-10
READY=T-11
WAITING=T-12 T-10 T-11'

run --merged T-9,T-10 --running T-11
check "waiting only for the running prerequisite" 0 'EDGES=4
LEVEL=1 T-11
LEVEL=2 T-12
WAITING=T-12 T-11'

run --failed T-10 --merged T-9
check "failed middle issue blocks only its dependent" 0 'EDGES=4
LEVEL=1 T-11
READY=T-11
BLOCKED=T-12 T-10'

run --failed T-9
check "failed root blocks the whole chain with the root as cause" 0 'EDGES=4
BLOCKED=T-10 T-9
BLOCKED=T-11 T-9
BLOCKED=T-12 T-9'

# --- 2. prerequisites outside the run -------------------------------------------
in='T-2 T-1'
run
check "unknown outside prerequisite blocks" 0 'EDGES=0
BLOCKED=T-2 T-1'

run --satisfied T-1
check "satisfied outside prerequisite: ready" 0 'EDGES=0
LEVEL=1 T-2
READY=T-2'

in='T-1
T-2 T-1'
run --satisfied T-1
check "reopened: --satisfied is ignored for an issue of the run" 0 'EDGES=1
LEVEL=1 T-1
LEVEL=2 T-2
READY=T-1
WAITING=T-2 T-1'

# --- 3. cycles ------------------------------------------------------------------
in='T-1 T-2
T-2 T-1
T-3 T-1
T-4'
run
check "cycle and its dependent are blocked, the rest runs" 0 'EDGES=3
LEVEL=1 T-4
READY=T-4
BLOCKED=T-1 cycle
BLOCKED=T-2 cycle
BLOCKED=T-3 cycle'

in='T-1 T-1'
run
check "self-dependency is a cycle" 0 'EDGES=1
BLOCKED=T-1 cycle'

# --- 4. input handling -----------------------------------------------------------
in=''
run
check "empty stdin" 0 'EDGES=0'

in='x-1'
run
check "bad id on stdin" 2 'ERROR=bad-id: x-1'

in='T-1 T-2x'
run
check "bad prerequisite id" 2 'ERROR=bad-id: T-2x'

in='T-1'
run --merged 'T-1,nope'
check "bad id in an option" 2 'ERROR=bad-id: nope'

in='T-1
T-1'
run
check "same id on two lines" 2 'ERROR=duplicate: T-1'

in='T-1'
run --failed
check "option without a value" 2 'ERROR=missing-value: --failed'

run --bogus
check "unknown argument" 2 'ERROR=unknown-arg: --bogus'

run --merged '' --running ''
check "empty option values" 0 'EDGES=0
LEVEL=1 T-1
READY=T-1'

[ "$fail" = 0 ] && echo "ALL OK"
exit "$fail"
