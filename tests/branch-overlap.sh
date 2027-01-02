#!/usr/bin/env bash
# Cases for skills/youtrack-task/scripts/branch-overlap.
# Usage: tests/branch-overlap.sh [path-to-script]
# Builds throwaway git repos. Set BASH_BIN to try another bash.
set -u
script=${1:-$(cd "$(dirname "$0")/.." && pwd)/skills/youtrack-task/scripts/branch-overlap}
fail=0
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com
export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

run() { local d=$1; shift; out=$(cd "$d" && "${BASH_BIN:-bash}" "$script" "$@" 2>&1); rc=$?; }
check() { # $1 = label ; $2 = expected exit code ; $3 = expected output
  if [ "$rc" = "$2" ] && [ "$out" = "$3" ]; then echo "ok   $1"; else
    echo "FAIL $1 (rc=$rc)"; printf '%s\n' "$out" | sed 's/^/     | /'; fail=1
  fi
}

# put <repo> <file> <content> : write one line and commit it
put() {
  mkdir -p "$(dirname "$1/$2")"
  printf '%s\n' "$3" > "$1/$2"
  git -C "$1" add -A && git -C "$1" commit -q -m "$2: $3"
}
# mk_repo <dir> : main holds the files a and b ; the checked out branch feat edits a
mk_repo() {
  git init -q -b main "$1"
  printf 'one\ntwo\nthree\nfour\nfive\n' > "$1/a"
  printf 'b\n' > "$1/b"
  git -C "$1" add -A && git -C "$1" commit -q -m first
  git -C "$1" checkout -q -b feat
  printf 'one\ntwo\nthree\nfour\nfive, edited\n' > "$1/a"
  git -C "$1" commit -q -a -m "edit a"
}
on_main() { local r=$1; shift; git -C "$r" checkout -q main; "$@"; git -C "$r" checkout -q feat; }

# --- 1. base unchanged -----------------------------------------------------------
r=$tmp/unchanged; mk_repo "$r"
run "$r" --base main
check "base unchanged" 0 'BEHIND=no
OVERLAP=no'

# --- 2. base changed another file ------------------------------------------------
r=$tmp/other; mk_repo "$r"; on_main "$r" put "$r" b changed
run "$r" --base main
check "base changed another file" 0 'BEHIND=yes
OVERLAP=no'

# --- 3. base changed the same file -----------------------------------------------
r=$tmp/same; mk_repo "$r"; on_main "$r" put "$r" a changed
run "$r" --base main
check "base changed the same file" 0 'BEHIND=yes
OVERLAP=yes
FILE=a'

# --- 4. after merging the base into the branch -----------------------------------
git -C "$r" merge -q -X ours -m "merge main" main >/dev/null
run "$r" --base main
check "after the base was merged in" 0 'BEHIND=no
OVERLAP=no'

# --- 5. --sha answers for that commit, not HEAD ----------------------------------
run "$r" --base main --sha HEAD~1
check "--sha of the commit before the merge" 0 'BEHIND=yes
OVERLAP=yes
FILE=a'

# --- 6. base renamed a file the branch edited ------------------------------------
r=$tmp/rename; mk_repo "$r"
rename_a() { git -C "$r" mv a renamed && git -C "$r" commit -q -m rename; }
on_main "$r" rename_a
run "$r" --base main
check "base renamed a file the branch edited" 0 'BEHIND=yes
OVERLAP=yes
FILE=a'

# --- 7. stale local main, moved origin/main --------------------------------------
r=$tmp/stale; mk_repo "$r"
git -C "$r" checkout -q -b upstream main; put "$r" a changed
git -C "$r" update-ref refs/remotes/origin/main upstream
git -C "$r" checkout -q feat
run "$r" --base main
check "stale local main sees nothing" 0 'BEHIND=no
OVERLAP=no'
run "$r" --base origin/main
check "moved origin/main overlaps" 0 'BEHIND=yes
OVERLAP=yes
FILE=a'

# --- 8. several files, paths with spaces and non-ASCII characters ----------------
r="$tmp/dir with space ü"; mk_repo "$r"
on_main "$r" put "$r" "sub/über uns.txt" base
git -C "$r" merge -q -m sync main
put "$r" "sub/über uns.txt" branch
put "$r" "sub/only branch" branch
on_main "$r" put "$r" "sub/über uns.txt" again
on_main "$r" put "$r" a changed
run "$tmp" --base main --dir "$r"
check "spaces and non-ASCII, --dir" 0 'BEHIND=yes
OVERLAP=yes
FILE=a
FILE=sub/über uns.txt'

git -C "$r" config diff.relative true
run "$r/sub" --base main
check "diff.relative in a subdirectory does not narrow the answer" 0 'BEHIND=yes
OVERLAP=yes
FILE=a
FILE=sub/über uns.txt'

# --- 9. errors -------------------------------------------------------------------
r=$tmp/errors; mk_repo "$r"
run "$r" --base nope
check "unknown base ref" 2 'ERROR=bad-ref: nope'
run "$r" --base main --sha nope
check "unknown commit" 2 'ERROR=bad-ref: nope'
run "$r"
check "no --base" 2 'ERROR=missing-value: --base'
run "$r" --base
check "option without a value" 2 'ERROR=missing-value: --base'
run "$r" --bogus x
check "unknown argument" 2 'ERROR=unknown-arg: --bogus'
run "$r" --base main --dir "$tmp/nowhere"
check "not a git directory" 2 "ERROR=not-in-git-repo: $tmp/nowhere"
git -C "$r" checkout -q --orphan unrelated; git -C "$r" commit -q -m unrelated
run "$r" --base main
check "unrelated histories" 2 'ERROR=no-merge-base: main'

[ "$fail" = 0 ] && echo "ALL OK"
exit "$fail"
