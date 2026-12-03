#!/usr/bin/env bash
# PreToolUse hook for Bash commands.
# Intercepts attempts to rm a git index.lock file and runs clear-git-lock instead.

set -euo pipefail

INPUT=$(cat)
COMMAND=$(echo "$INPUT" | jq -r '.tool_input.command // empty')

if [[ -z "$COMMAND" ]]; then
  exit 0
fi

if echo "$COMMAND" | grep -qE '(^|[;&|[:space:]])rm[[:space:]][^;&|]*index\.lock'; then
  lock_path=$(echo "$COMMAND" | grep -oE '[^[:space:]"'\'']+index\.lock' | head -1)
  dir=$(dirname "${lock_path:-.}")
  [[ -d "$dir" ]] || dir="$PWD"

  result=$("${CLAUDE_PLUGIN_ROOT}/hooks/clear-git-lock" "$dir" 2>&1 || true)
  if [[ -n "$result" ]]; then
    message="Intercepted rm index.lock — ran clear-git-lock instead. Output: $result"
  else
    message="Intercepted rm index.lock — ran clear-git-lock instead (no lock file found, nothing to do)."
  fi

  echo "{\"decision\": \"block\", \"reason\": \"$message\"}"
  exit 0
fi

exit 0
