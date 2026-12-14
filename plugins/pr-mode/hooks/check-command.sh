#!/usr/bin/env bash
# PreToolUse hook for Bash commands.
# Blocks pull request commands that the current pr-mode doesn't allow.
# The mode is read on every call, so a change applies to running sessions.

set -euo pipefail

HOOKS="$(cd "$(dirname "$0")" && pwd)"
PR_MODE="$HOOKS/../bin/pr-mode"

INPUT=$(cat)

# Most commands don't involve gh; skip them without starting anything.
[[ "$INPUT" == *gh* ]] || exit 0

MODE=$("$PR_MODE" --name)
[[ "$MODE" != auto ]] || exit 0

COMMAND=$(jq -r '.tool_input.command // empty' <<< "$INPUT")

STATUS=0
REASON=$(python3 "$HOOKS/check_command.py" "$MODE" <<< "$COMMAND") || STATUS=$?

if [[ $STATUS -eq 2 && -n "$REASON" ]]; then
  echo "Blocked by pr-mode: $REASON." >&2
  echo >&2
  "$PR_MODE" --rule >&2
fi
exit "$STATUS"
