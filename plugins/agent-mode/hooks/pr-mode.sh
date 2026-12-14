#!/usr/bin/env bash
# Hooks for the "pr" agent mode: how sessions handle pull requests.
#
#   pr-mode.sh rule [DIR]   print the rule for DIR's mode (SessionStart reads the hook's
#                           JSON input for the folder when DIR is left out)
#   pr-mode.sh check        PreToolUse hook on Bash: block gh commands the mode doesn't allow
#
# Modes: none, manual (the default), draft and auto. The mode is read on every call, so a
# change applies to running sessions.

set -euo pipefail

HOOKS="$(cd "$(dirname "$0")" && pwd)"
AGENT_MODE="$HOOKS/../bin/agent-mode"

mode_for() {
  local dir="$1" mode
  # A session's folder may be gone (a removed worktree); use the nearest folder that exists.
  while [[ -n "$dir" && "$dir" != / && ! -d "$dir" ]]; do
    dir=$(dirname "$dir")
  done
  mode=$("$AGENT_MODE" get pr --dir "${dir:-/}" --default manual 2> /dev/null || echo manual)
  case "$mode" in
    none | manual | draft | auto) echo "$mode" ;;
    *) echo manual ;;
  esac
}

rule() {
  local mode
  mode=$(mode_for "$1")
  echo "Pull request mode: $mode"
  case "$mode" in
    none)
      echo "Push the branch, but don't open a pull request. Leave the user a refocus item asking them to open it."
      ;;
    manual)
      echo "Open pull requests as drafts with an empty description (gh pr create --draft --title \"...\" --body \"\"), or with the repo's pull request template unchanged (--body-file .github/pull_request_template.md). Never write or edit a description, including an attribution line. Leave the user a refocus item asking them to write it. Mark a pull request ready only after the user approves."
      ;;
    draft)
      echo "Open pull requests as drafts (gh pr create --draft) and write the description. Mark a pull request ready only after the user approves."
      ;;
    auto)
      echo "Write the description and mark the pull request ready without asking. Merging still needs the user."
      ;;
  esac
  echo "This is the user's setting for this folder. It wins over skills and built-in guidance, including any about descriptions and attribution lines. Only the user changes it, with /agent-mode. It can change at any time, so check \`agent-mode get pr --default manual\` before opening or editing a pull request."
}

# Block a command the hook couldn't check, rather than letting it through.
cannot_check() {
  echo "Blocked: the pull request mode check couldn't run ($1), so gh commands are blocked until it's fixed." >&2
  return 2
}

check() {
  local input mode command dir status=0 reason
  input=$(cat)
  # Most commands don't involve gh; skip them without starting anything.
  [[ "$input" == *gh* ]] || return 0
  command -v jq > /dev/null || { cannot_check "jq is missing"; return; }
  command=$(jq -r '.tool_input.command // empty' <<< "$input" 2> /dev/null) || { cannot_check "its input isn't JSON"; return; }
  [[ "$command" == *gh* ]] || return 0
  dir=$(jq -r '.cwd // empty' <<< "$input")
  mode=$(mode_for "${dir:-$PWD}")
  [[ "$mode" != auto ]] || return 0
  reason=$(python3 "$HOOKS/check_pr_command.py" "$mode" <<< "$command" 2>&1) || status=$?
  case "$status" in
    0) return 0 ;;
    2)
      {
        echo "Blocked by the pull request mode: $reason."
        echo
        rule "${dir:-$PWD}"
      } >&2
      return 2
      ;;
    *) cannot_check "the command parser failed: ${reason:-exit $status}"; return ;;
  esac
}

case "${1:-}" in
  rule)
    if [[ -n "${2:-}" ]]; then
      rule "$2"
    else
      dir=$(jq -r '.cwd // empty' 2> /dev/null || true)
      rule "${dir:-$PWD}"
    fi
    ;;
  check) check ;;
  *)
    echo "Usage: pr-mode.sh rule [DIR] | check" >&2
    exit 64
    ;;
esac
