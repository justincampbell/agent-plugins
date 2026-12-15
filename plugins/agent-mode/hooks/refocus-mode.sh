#!/usr/bin/env bash
# SessionStart hook for the "refocus" agent mode: whether sessions ask through refocus.
#
#   refocus-mode.sh        reads the hook's JSON input (cwd, session_id)
#
# When the session's folder has `refocus off`, this turns refocus off for the session
# with `refocus mode off --session ID`, so it asks in chat. With `on` or nothing set it
# does nothing, and refocus's own default applies. It runs at session start only: a
# folder change reaches new sessions, and resuming a session applies the folder's `off`
# again. `/refocus on|off` changes one session.

set -uo pipefail

HOOKS="$(cd "$(dirname "$0")" && pwd)"
AGENT_MODE="$HOOKS/../bin/agent-mode"

command -v refocus > /dev/null || exit 0
command -v jq > /dev/null || exit 0

input=$(cat)
dir=$(jq -r '.cwd // empty' <<< "$input" 2> /dev/null)
session=$(jq -r '.session_id // empty' <<< "$input" 2> /dev/null)
[[ -n "$session" ]] || exit 0
dir=${dir:-$PWD}
# A session's folder may be gone (a removed worktree); use the nearest folder that exists.
while [[ -n "$dir" && "$dir" != / && ! -d "$dir" ]]; do
  dir=$(dirname "$dir")
done

mode=$("$AGENT_MODE" get refocus --dir "${dir:-/}" 2> /dev/null) || exit 0
[[ "$mode" == off ]] || exit 0

refocus mode off --session "$session" > /dev/null 2>&1 || exit 0
echo "refocus is off for this session: agent-mode sets it off for this folder. Ask in chat, one question per turn, not with refocus ask. /refocus on turns it back on for this session."
