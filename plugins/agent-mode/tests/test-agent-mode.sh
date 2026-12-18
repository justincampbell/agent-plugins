#!/usr/bin/env bash
# Tests for agent-mode and its pull request and refocus hooks

set -uo pipefail

PLUGIN="$(cd "$(dirname "$0")/.." && pwd)"
AGENT_MODE="$PLUGIN/bin/agent-mode"
PR_HOOK="$PLUGIN/hooks/pr-mode.sh"
PASS=0
FAIL=0

# Never touch the real modes: a scratch home with an org, a repo and its worktree.
SCRATCH="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$SCRATCH"' EXIT
export HOME="$SCRATCH/home" XDG_CONFIG_HOME="$SCRATCH/config"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
ORG="$HOME/Code/org"
REPO="$ORG/repo"
WORKTREE="$ORG/repo-feature"
OTHER="$ORG/other"
mkdir -p "$REPO/sub" "$OTHER" "$SCRATCH/outside"
git -C "$REPO" init -q -b main
git -C "$REPO" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m init
git -C "$REPO" worktree add -q -b feature "$WORKTREE"
MODES_FILE="$XDG_CONFIG_HOME/agent-mode/modes"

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

get() {
  "$AGENT_MODE" get "$@" 2>&1
}

echo "=== agent-mode ==="

# Saving and reading
get pr --dir "$HOME" > /dev/null
assert_equal "an unset key fails" 1 "$?"
assert_equal "--default fills in an unset key" manual "$(get pr --dir "$HOME" --default manual)"
assert_equal "set prints the scope" "pr is auto in ~" "$(cd "$REPO" && "$AGENT_MODE" set pr auto --home)"
assert_equal "--home saves the home folder" "~	pr	auto" "$(cat "$MODES_FILE")"
assert_equal "home applies everywhere below it" auto "$(get pr --dir "$REPO/sub")"

# With no scope, set and unset use the current folder: the top of its repo inside one
assert_equal "no scope outside a repo is the current folder" "pr is none in ~/Code" "$(cd "$HOME/Code" && "$AGENT_MODE" set pr none)"
assert_equal "no scope in a repo's subfolder is the repo" "pr is none in ~/Code/org/repo" "$(cd "$REPO/sub" && "$AGENT_MODE" set pr none)"
assert_equal "--here is the same as no scope" "pr is none in ~/Code/org/repo" "$(cd "$REPO" && "$AGENT_MODE" set pr none --here)"
assert_equal "home is unchanged" auto "$(get pr --dir "$HOME")"
assert_equal "unset with no scope says what still applies" \
  "pr is no longer set in ~/Code/org/repo"$'\n'"pr is still none there, from ~/Code" \
  "$(cd "$REPO" && "$AGENT_MODE" unset pr)"
(cd "$HOME/Code" && "$AGENT_MODE" unset pr > /dev/null)
assert_equal "unset leaves wider folders alone" auto "$(get pr --dir "$REPO")"
assert_equal "a key only reads its own value" 1 "$(get linear --dir "$REPO" > /dev/null; echo $?)"

# Scopes: the most specific folder wins
(cd "$REPO/sub" && "$AGENT_MODE" set pr manual --org > /dev/null)
assert_equal "--org is the folder holding the repo" "~/Code/org" "$("$AGENT_MODE" where pr --dir "$OTHER")"
assert_equal "org applies to other repos in it" manual "$(get pr --dir "$OTHER")"
assert_equal "home still applies outside the org" auto "$(get pr --dir "$HOME/Code")"
(cd "$REPO/sub" && "$AGENT_MODE" set pr draft --repo > /dev/null)
assert_equal "repo wins over org" draft "$(get pr --dir "$REPO/sub")"
assert_equal "a sibling repo keeps the org mode" manual "$(get pr --dir "$OTHER")"
assert_equal "a folder sharing a name prefix isn't inside" manual "$(mkdir -p "$ORG/repo2" && get pr --dir "$ORG/repo2")"

# Worktrees follow their main clone
assert_equal "a worktree uses the repo's mode" draft "$(get pr --dir "$WORKTREE")"
assert_equal "where names the main clone for a worktree" "~/Code/org/repo" "$("$AGENT_MODE" where pr --dir "$WORKTREE")"
(cd "$WORKTREE" && "$AGENT_MODE" set linear none --repo > /dev/null)
assert_equal "--repo in a worktree saves the main clone" none "$(get linear --dir "$REPO")"

# A worktree can hold its own mode
assert_equal "no scope in a worktree saves the worktree" "pr is none in ~/Code/org/repo-feature" "$(cd "$WORKTREE" && "$AGENT_MODE" set pr none)"
assert_equal "the worktree's own mode wins" none "$(get pr --dir "$WORKTREE")"
assert_equal "where names the worktree" "~/Code/org/repo-feature" "$("$AGENT_MODE" where pr --dir "$WORKTREE")"
assert_equal "the main clone keeps the repo's mode" draft "$(get pr --dir "$REPO")"
(cd "$WORKTREE" && "$AGENT_MODE" unset pr > /dev/null)
assert_equal "unset in a worktree falls back to the repo" draft "$(get pr --dir "$WORKTREE")"
"$AGENT_MODE" set pr auto --dir "$WORKTREE" > /dev/null
assert_equal "--dir saves a worktree as given" auto "$(get pr --dir "$WORKTREE")"
"$AGENT_MODE" unset pr --dir "$WORKTREE" > /dev/null

# Changing and removing
(cd "$REPO" && "$AGENT_MODE" set pr none --repo > /dev/null)
assert_equal "set replaces the value for that folder" 1 "$(grep -c $'^~/Code/org/repo\tpr\t' "$MODES_FILE")"
assert_equal "the new value applies" none "$(get pr --dir "$REPO")"
(cd "$REPO" && "$AGENT_MODE" unset pr --repo > /dev/null)
assert_equal "unset falls back to the org" manual "$(get pr --dir "$REPO")"
"$AGENT_MODE" set pr draft --dir "$SCRATCH/outside" > /dev/null
assert_equal "a folder outside home is saved as is" draft "$(get pr --dir "$SCRATCH/outside")"
assert_contains "list shows every mode" "linear     none       ~/Code/org/repo" "$("$AGENT_MODE")"

# Bad input
"$AGENT_MODE" set PR auto > /dev/null 2>&1
assert_equal "rejects a key that isn't lowercase" 64 "$?"
"$AGENT_MODE" set pr "two words" > /dev/null 2>&1
assert_equal "rejects a value with spaces" 64 "$?"
(cd "$SCRATCH/outside" && "$AGENT_MODE" set pr auto --repo > /dev/null 2>&1)
assert_equal "--repo outside a repo fails" 64 "$?"
"$AGENT_MODE" get pr --dir "$SCRATCH/missing" > /dev/null 2>&1
assert_equal "a missing folder fails" 64 "$?"

"$AGENT_MODE" get pr --dir "" > /dev/null 2>&1
assert_equal "an empty folder fails" 64 "$?"
"$AGENT_MODE" get pr --dir > /dev/null 2>&1
assert_equal "--dir without a folder fails" 64 "$?"
"$AGENT_MODE" set pr auto --home extra > /dev/null 2>&1
assert_equal "an extra argument fails" 64 "$?"
assert_contains "an unset key says so" "linear is not set here" "$("$AGENT_MODE" get linear --dir "$OTHER" 2>&1)"

# Two changes at once both land
for n in 1 2 3 4 5 6 7 8 9 10 11 12; do "$AGENT_MODE" set "k$n" v --home > /dev/null & done
wait
assert_equal "parallel sets keep every key" 12 "$(grep -c $'^~\tk[0-9]*\tv$' "$MODES_FILE")"
assert_equal "no lock is left behind" no "$([[ -e "$MODES_FILE.lock" ]] && echo yes || echo no)"
for n in 1 2 3 4 5 6 7 8 9 10 11 12; do "$AGENT_MODE" unset "k$n" --home > /dev/null; done

# A home folder with characters awk would treat specially
ODD="$SCRATCH/a&b\\c"
mkdir -p "$ODD/proj"
assert_equal "a home path with & and \\ still matches" draft "$(HOME="$ODD" XDG_CONFIG_HOME="$SCRATCH/odd-config" bash -c '"$0" set pr draft --home > /dev/null && "$0" get pr --dir "$HOME/proj"' "$AGENT_MODE")"

echo
echo "=== pull request hooks ==="

run_hook() {
  jq -n --arg command "$1" --arg cwd "$HOME" '{tool_name: "Bash", cwd: $cwd, tool_input: {command: $command}}' | bash "$PR_HOOK" check
}

# assert_modes COMMAND NONE MANUAL DRAFT AUTO — the exit status in each mode, set for home
assert_modes() {
  local command="$1" actual="" mode
  shift
  for mode in none manual draft auto; do
    "$AGENT_MODE" set pr "$mode" --home > /dev/null
    run_hook "$command" > /dev/null 2>&1
    actual="$actual $?"
  done
  assert_equal "${command//$'\n'/\\n}" " $*" "$actual"
}

# Per folder: the hook reads the mode for the session's folder
"$AGENT_MODE" set pr auto --home > /dev/null
(cd "$REPO" && "$AGENT_MODE" set pr manual --repo > /dev/null)
in_repo=$(jq -n --arg cwd "$WORKTREE" '{cwd: $cwd, tool_input: {command: "gh pr create -d -t x -b text"}}' | bash "$PR_HOOK" check > /dev/null 2>&1; echo $?)
assert_equal "a worktree session gets the repo's mode" 2 "$in_repo"
(cd "$WORKTREE" && "$AGENT_MODE" set pr draft > /dev/null)
in_worktree=$(jq -n --arg cwd "$WORKTREE" '{cwd: $cwd, tool_input: {command: "gh pr create -d -t x -b text"}}' | bash "$PR_HOOK" check > /dev/null 2>&1; echo $?)
assert_equal "a worktree session gets the worktree's own mode" 0 "$in_worktree"
(cd "$WORKTREE" && "$AGENT_MODE" unset pr > /dev/null)
at_home=$(jq -n --arg cwd "$HOME" '{cwd: $cwd, tool_input: {command: "gh pr create -d -t x -b text"}}' | bash "$PR_HOOK" check > /dev/null 2>&1; echo $?)
assert_equal "a home session gets the home mode" 0 "$at_home"
rule=$(jq -n --arg cwd "$REPO" '{cwd: $cwd}' | CLAUDE_PLUGIN_ROOT="$PLUGIN" bash -c "$(jq -r '.hooks.SessionStart[0].hooks[0].command' "$PLUGIN/hooks/hooks.json")")
assert_contains "session start prints the folder's rule" "Pull request mode: manual" "$rule"
assert_contains "the rule wins over skills" "wins over skills and built-in guidance" "$rule"
message=$(jq -n --arg cwd "$REPO" '{cwd: $cwd, tool_input: {command: "gh pr create --draft --title x --body text"}}' | bash "$PR_HOOK" check 2>&1)
assert_contains "a block says why" "writes the pull request description" "$message"
assert_contains "a block restates the rule" "Pull request mode: manual" "$message"
(cd "$REPO" && "$AGENT_MODE" unset pr --repo > /dev/null)
"$AGENT_MODE" unset pr --home > /dev/null
assert_contains "no mode means manual" "Pull request mode: manual" "$(bash "$PR_HOOK" rule "$HOME")"
"$AGENT_MODE" set pr bogus --home > /dev/null
assert_contains "an unknown mode means manual" "Pull request mode: manual" "$(bash "$PR_HOOK" rule "$HOME")"

# A session whose folder is gone uses the nearest folder that still exists
(cd "$REPO" && "$AGENT_MODE" set pr none --repo > /dev/null)
gone=$(jq -n --arg cwd "$REPO/deleted/worktree" '{cwd: $cwd, tool_input: {command: "gh pr create -d -t x -b \"\""}}' | bash "$PR_HOOK" check > /dev/null 2>&1; echo $?)
assert_equal "a deleted folder uses its repo's mode" 2 "$gone"
(cd "$REPO" && "$AGENT_MODE" unset pr --repo > /dev/null)

# When the check can't run, gh commands are blocked
broken=$(printf 'not json but mentions gh' | bash "$PR_HOOK" check 2>&1; echo "exit $?")
assert_contains "input that isn't JSON blocks" "exit 2" "$broken"
assert_contains "and says why" "couldn't run" "$broken"
assert_equal "a gh path alone doesn't trigger the full check" 0 "$(jq -n --arg cwd "$HOME/gh-watch" '{cwd: $cwd, tool_input: {command: "ls"}}' | bash "$PR_HOOK" check > /dev/null 2>&1; echo $?)"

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

echo "=== refocus hook ==="

REFOCUS_HOOK="$PLUGIN/hooks/refocus-mode.sh"
# A stand-in refocus that records how it was called
FAKE_BIN="$SCRATCH/fake-bin"
REFOCUS_LOG="$SCRATCH/refocus.log"
mkdir -p "$FAKE_BIN"
printf '#!/usr/bin/env bash\necho "$*" >> "%s"\n' "$REFOCUS_LOG" > "$FAKE_BIN/refocus"
chmod +x "$FAKE_BIN/refocus"

refocus_hook() {
  rm -f "$REFOCUS_LOG"
  jq -n --arg cwd "$1" --arg sid "${2:-sess-1}" '{cwd: $cwd, session_id: $sid}' \
    | CLAUDE_PLUGIN_ROOT="$PLUGIN" PATH="$FAKE_BIN:$PATH" bash -c "$(jq -r '.hooks.SessionStart[0].hooks[1].command' "$PLUGIN/hooks/hooks.json")" 2>&1
}
refocus_calls() { cat "$REFOCUS_LOG" 2> /dev/null; }

"$AGENT_MODE" unset refocus --dir "$HOME" > /dev/null 2>&1
out=$(refocus_hook "$REPO")
assert_equal "nothing set: refocus isn't called" "" "$(refocus_calls)"
assert_equal "nothing set: no message" "" "$out"

"$AGENT_MODE" set refocus off --dir "$ORG" > /dev/null
out=$(refocus_hook "$REPO/sub" sess-2)
assert_equal "off for the org: the session is turned off" "mode off --session sess-2" "$(refocus_calls)"
assert_contains "off: the session is told to ask in chat" "Ask in chat" "$out"

refocus_hook "$WORKTREE" > /dev/null
assert_equal "a worktree follows its main clone" "mode off --session sess-1" "$(refocus_calls)"

"$AGENT_MODE" set refocus on --dir "$REPO" > /dev/null
refocus_hook "$REPO" > /dev/null
assert_equal "on for the repo wins over off for the org" "" "$(refocus_calls)"

refocus_hook "$OTHER/gone/deeper" > /dev/null
assert_equal "a gone folder uses the nearest one that exists" "mode off --session sess-1" "$(refocus_calls)"

rm -f "$REFOCUS_LOG"
jq -n --arg cwd "$OTHER" '{cwd: $cwd}' | PATH="$FAKE_BIN:$PATH" bash "$REFOCUS_HOOK" > /dev/null 2>&1
assert_equal "no session id: refocus isn't called" "" "$(refocus_calls)"

out=$(jq -n --arg cwd "$OTHER" '{cwd: $cwd, session_id: "s"}' | PATH="/usr/bin:/bin" bash "$REFOCUS_HOOK" 2>&1; echo "exit=$?")
assert_equal "refocus not installed: nothing happens" "exit=0" "$out"

"$AGENT_MODE" unset refocus --dir "$ORG" > /dev/null
"$AGENT_MODE" unset refocus --dir "$REPO" > /dev/null

echo
echo "--- Results: $PASS passed, $FAIL failed ---"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1
