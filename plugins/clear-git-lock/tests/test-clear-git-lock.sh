#!/usr/bin/env bash
# Tests for clear-git-lock.sh hook

set -uo pipefail

export CLAUDE_PLUGIN_ROOT
CLAUDE_PLUGIN_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOOK="$CLAUDE_PLUGIN_ROOT/hooks/clear-git-lock.sh"
PASS=0
FAIL=0

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
git init -q "$TMP/repo"
git -C "$TMP/repo" commit -q --allow-empty -m init
git -C "$TMP/repo" worktree add -q "$TMP/wt" -b wt

run_hook() {
  (cd "$TMP/repo" && echo "{\"tool_input\":{\"command\":$(printf '%s' "$1" | jq -Rs .)}}" | bash "$HOOK")
}

pass() { echo "PASS: $1"; PASS=$((PASS + 1)); }
fail() { echo "FAIL: $1"; FAIL=$((FAIL + 1)); }

assert_clears() {
  local desc="$1" command="$2" lock="$3" output
  touch "$lock"
  output=$(run_hook "$command")
  if echo "$output" | grep -q '"block"' && [[ ! -e "$lock" ]]; then pass "$desc"; else fail "$desc (output: '$output')"; fi
}

assert_allow() {
  local desc="$1" command="$2" output
  output=$(run_hook "$command")
  if [[ -z "$output" ]]; then pass "$desc"; else fail "$desc (expected allow, got: '$output')"; fi
}

assert_clears "rm -f relative lock" 'rm -f .git/index.lock' "$TMP/repo/.git/index.lock"
assert_clears "rm absolute lock" "rm $TMP/repo/.git/index.lock" "$TMP/repo/.git/index.lock"
assert_clears "rm quoted lock" "rm -f \"$TMP/repo/.git/index.lock\"" "$TMP/repo/.git/index.lock"
assert_clears "rm worktree lock" "rm -f $TMP/repo/.git/worktrees/wt/index.lock" "$TMP/repo/.git/worktrees/wt/index.lock"
assert_clears "rm chained after cd" "cd $TMP/repo && rm -f .git/index.lock" "$TMP/repo/.git/index.lock"

output=$(run_hook 'rm -f .git/index.lock')
if echo "$output" | grep -q 'nothing to do'; then pass "no lock is a no-op"; else fail "no lock is a no-op (output: '$output')"; fi

assert_allow "rm of another file" 'rm -f /tmp/foo.txt'
assert_allow "index.lock mentioned outside rm" 'git commit -m "explain index.lock"'
assert_allow "word ending in rm" 'git perform-thing index.lock'

echo
echo "--- Results: $PASS passed, $FAIL failed ---"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1
