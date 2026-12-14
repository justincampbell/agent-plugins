#!/usr/bin/env bash
# Tests for the pr-mode command and hooks

set -uo pipefail

PLUGIN="$(cd "$(dirname "$0")/.." && pwd)"
PR_MODE="$PLUGIN/bin/pr-mode"
HOOK="$PLUGIN/hooks/check-command.sh"
PASS=0
FAIL=0

# Never touch the real setting.
XDG_STATE_HOME="$(mktemp -d)"
export XDG_STATE_HOME
trap 'rm -rf "$XDG_STATE_HOME"' EXIT
STATE_FILE="$XDG_STATE_HOME/claude/pr-mode"

assert_equal() {
  local desc="$1" expected="$2" actual="$3"
  if [[ "$actual" == "$expected" ]]; then
    echo "PASS: $desc"
    PASS=$((PASS + 1))
  else
    echo "FAIL: $desc (expected '$expected', got '$actual')"
    FAIL=$((FAIL + 1))
  fi
}

assert_contains() {
  local desc="$1" expected="$2" actual="$3"
  if [[ "$actual" == *"$expected"* ]]; then
    echo "PASS: $desc"
    PASS=$((PASS + 1))
  else
    echo "FAIL: $desc (expected to contain '$expected', got '$actual')"
    FAIL=$((FAIL + 1))
  fi
}

run_hook() {
  jq -n --arg command "$1" '{tool_name: "Bash", tool_input: {command: $command}}' | bash "$HOOK"
}

# assert_modes COMMAND NONE MANUAL DRAFT AUTO — the exit status in each mode
assert_modes() {
  local command="$1" actual="" mode
  shift
  for mode in none manual draft auto; do
    "$PR_MODE" "$mode" > /dev/null
    run_hook "$command" > /dev/null 2>&1
    actual="$actual $?"
  done
  assert_equal "${command//$'\n'/\\n}" " $*" "$actual"
}

echo "=== pr-mode tests ==="
echo

# The command and its saved setting
assert_equal "defaults to manual with no file" manual "$("$PR_MODE" --name)"
"$PR_MODE" draft > /dev/null
assert_equal "saves the mode" draft "$(cat "$STATE_FILE")"
assert_equal "reads the saved mode" draft "$("$PR_MODE" --name)"
"$PR_MODE" bogus > /dev/null 2>&1
assert_equal "rejects an unknown mode" 64 "$?"
assert_equal "an unknown mode changes nothing" draft "$("$PR_MODE" --name)"
echo garbage > "$STATE_FILE"
assert_equal "a corrupt file means manual" manual "$("$PR_MODE" --name)"
: > "$STATE_FILE"
assert_equal "an empty file means manual" manual "$("$PR_MODE" --name)"
assert_contains "setting prints the new rule" "Pull request mode: none" "$("$PR_MODE" none)"
assert_contains "no argument shows the mode" "Current mode: none" "$("$PR_MODE")"
assert_equal "state falls back to ~/.local/state" auto \
  "$(unset XDG_STATE_HOME; HOME="$STATE_FILE-home"; export HOME; "$PR_MODE" auto > /dev/null; cat "$HOME/.local/state/claude/pr-mode")"

# The hooks' wiring and messages
session_start=$(jq -r '.hooks.SessionStart[0].hooks[0].command' "$PLUGIN/hooks/hooks.json")
"$PR_MODE" manual > /dev/null
rule=$(CLAUDE_PLUGIN_ROOT="$PLUGIN" bash -c "$session_start")
assert_contains "session start prints the rule" "Pull request mode: manual" "$rule"
assert_contains "the rule wins over skills" "wins over skills and built-in guidance" "$rule"
message=$(run_hook 'gh pr create --draft --title x --body "Adds retries"' 2>&1)
assert_contains "a block says why" "writes the pull request description" "$message"
assert_contains "a block restates the rule" "$rule" "$message"

# Cases from the issue: none manual draft auto
assert_modes 'gh pr create --draft --title x --body ""' 2 0 0 0
assert_modes 'gh pr create --draft --title x --body-file .github/pull_request_template.md' 2 0 0 0
assert_modes 'gh pr create --draft --title x --body "Adds retries"' 2 2 0 0
assert_modes 'gh pr create --title x --body "Adds retries"' 2 2 2 0
assert_modes 'gh pr create --draft --fill' 2 2 0 0
assert_modes 'gh pr edit 12 --body "new"' 0 2 0 0
assert_modes 'gh pr edit 12 --title "t"' 0 0 0 0
assert_modes 'gh pr ready 12' 0 0 0 0
assert_modes 'gh api -X POST repos/a/b/pulls -f head=x -f base=main' 2 0 0 0
assert_modes 'gh api -X PATCH repos/a/b/pulls/12 -f body=hi' 0 2 0 0
assert_modes 'git push -u origin HEAD' 0 0 0 0

# gh pr create: ways to spell the options
assert_modes 'gh pr create --draft --title x --body=' 2 0 0 0
assert_modes 'gh pr create --draft --title x --body="Adds retries"' 2 2 0 0
assert_modes "gh pr create -d -t x -b ''" 2 0 0 0
assert_modes "gh pr create -dt x -b 'text'" 2 2 0 0
assert_modes 'gh pr create -dbtext -t x' 2 2 0 0
assert_modes 'gh pr create -df' 2 2 0 0
assert_modes 'gh pr create -d --fill-verbose' 2 2 0 0
assert_modes 'gh pr create -d -t x -F notes.md' 2 2 0 0
assert_modes 'gh pr create -d -t x -F -' 2 2 0 0
assert_modes 'gh pr create -d -t x -b "" --attach a.png' 2 2 0 0
assert_modes 'gh pr create -d -t x -b "$BODY"' 2 2 0 0
assert_modes 'gh pr create --draft=false -t x -b ""' 2 2 2 0
assert_modes 'gh pr create --title "--draft" --body ""' 2 2 2 0
assert_modes 'gh pr create --title "add --body flag" --draft --body ""' 2 0 0 0
assert_modes 'gh pr new -d -t x -b text' 2 2 0 0
assert_modes 'gh pr -R a/b create -d -t x -b text' 2 2 0 0
assert_modes 'gh pr create --web' 2 0 0 0
assert_modes 'gh pr create --help' 0 0 0 0

# Templates
assert_modes 'gh pr create -d -t x -F PULL_REQUEST_TEMPLATE.md' 2 0 0 0
assert_modes 'gh pr create -d -t x -F .github/PULL_REQUEST_TEMPLATE/bug.md' 2 0 0 0
assert_modes 'gh pr create -d -t x -F /src/app/.github/pull_request_template.md' 2 0 0 0
assert_modes 'gh pr create -d -t x -F /tmp/pull_request_template.md' 2 2 0 0

# Editing
assert_modes 'gh pr edit 12 --body ""' 0 2 0 0
assert_modes 'gh pr edit 12 -F .github/pull_request_template.md' 0 2 0 0
assert_modes 'gh pr edit 12 --add-label body' 0 0 0 0

# gh api
assert_modes 'gh api repos/a/b/pulls' 0 0 0 0
assert_modes 'gh api "repos/a/b/pulls?state=open"' 0 0 0 0
assert_modes 'gh api repos/a/b/pulls -f title=x -f head=x -f base=main' 2 0 0 0
assert_modes 'gh api repos/a/b/pulls -f head=x -f body=text' 2 2 0 0
assert_modes 'gh api "repos/$REPO/pulls" -f head=x -F body=@notes.md' 2 2 0 0
assert_modes 'gh api repos/a/b/pulls -f head=x -F draft=false' 2 2 2 0
assert_modes 'gh api repos/{owner}/{repo}/pulls --input pr.json' 2 2 0 0
assert_modes 'gh api --method=PATCH /repos/a/b/pulls/12 -f title=t' 0 0 0 0
assert_modes 'gh api -XPATCH /repos/a/b/pulls/12 --raw-field body=hi' 0 2 0 0
assert_modes 'gh api repos/a/b/pulls/12/comments -f body=hi' 0 0 0 0
assert_modes 'gh api graphql -f query="mutation { createPullRequest(input: {title: \"x\"}) { clientMutationId } }"' 2 0 0 0
assert_modes 'gh api graphql -f query="mutation { updatePullRequest(input: {body: \"x\"}) { clientMutationId } }"' 0 2 0 0

# Quoting, heredocs and chaining
assert_modes 'gh pr create --draft --title "x" --body "$(cat <<EOF
## Summary
It'"'"'s "quoted" (and unbalanced :)

Generated with Claude Code
EOF
)"' 2 2 0 0
assert_modes 'gh pr create --title "x" --body "$(cat <<'"'EOF'"'
Pass --draft to gh pr create
EOF)"' 2 2 2 0
assert_modes 'gh pr create --title x --body "$(cat <<EOF
text
EOF
)" --draft' 2 2 0 0
assert_modes 'gh pr create \
  --draft \
  --title x \
  --body ""' 2 0 0 0
assert_modes 'git push -u origin HEAD && gh pr create --draft --fill; echo done' 2 2 0 0
assert_modes 'gh pr create -d -t x -b "" && gh pr edit --body text' 2 2 0 0
assert_modes 'gh pr create -d -t x -b ""; gh pr create -t y -b ""' 2 2 2 0
assert_modes 'URL=$(gh pr create -t x -b "" 2>&1 | tail -1)' 2 2 2 0
assert_modes 'echo `gh pr create -t x -b ""`' 2 2 2 0
assert_modes '(cd repo && gh pr create -t x -b "")' 2 2 2 0
assert_modes 'if ! gh pr create -t x -b ""; then echo no; fi' 2 2 2 0
assert_modes 'GH_TOKEN=x gh pr create -t x -b ""' 2 2 2 0
assert_modes 'timeout 30 /opt/homebrew/bin/gh pr create -t x -b ""' 2 2 2 0
assert_modes 'bash -lc "gh pr create -t x -b text"' 2 2 2 0
assert_modes 'cat > notes <<EOF && gh pr create -t x -b ""
text
EOF' 2 2 2 0
assert_modes 'echo $((1 << 2))
gh pr create -t x -b ""' 2 2 2 0
assert_modes 'bash <<EOF
gh pr create -t x -b ""
EOF' 2 2 2 0

# Mentioning a command isn't running it
assert_modes 'git commit -m "Block gh pr create --body text"' 0 0 0 0
assert_modes 'echo gh pr create --fill' 0 0 0 0
assert_modes '# gh pr create --fill' 0 0 0 0
assert_modes "rg 'gh pr create' && gh pr view" 0 0 0 0
assert_modes 'git commit -F - <<EOF
gh pr create --title x --body "text"
EOF' 0 0 0 0

echo
echo "--- Results: $PASS passed, $FAIL failed ---"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1
