#!/usr/bin/env bash
# PreToolUse hook for Bash commands.
# Blocks inline scripts that edit files:
#   - Python: python -c / python - <<EOF / python <<EOF that writes files
#   - Perl:   perl -i (in-place edit) or perl -e / heredoc with a write-mode open
# Editing via inline scripts is error-prone and loses the anchoring that the
# Read/Edit/Write tools provide. Running a real script file and read-only
# inline scripts (parsing JSON, filtering to stdout) are allowed.

set -euo pipefail

WORD_START='(^|[^A-Za-z0-9_./-])'
INLINE_PYTHON="${WORD_START}python[0-9.]*[[:space:]]+(-[a-zA-Z]*c[[:space:]]|-[[:space:]]*<<|<<|-[[:space:]])"
PERL_INVOCATION="${WORD_START}perl[0-9.]*[[:space:]]"
PERL_IN_PLACE_FLAG='[[:space:]]-[0-9a-z]*i([^A-Za-z0-9]|$)'

PYTHON_WRITE_PATTERNS=(
  "open\([^)]*['\"]([wax]|r\+)[bt+]*['\"]"
  "open\([^)]*mode[[:space:]]*=[[:space:]]*['\"]([wax]|r\+)"
  "\.write_(text|bytes)\("
  "\.writelines\("
  "\.write\("
  "os\.(replace|rename)\("
  "shutil\.(copy|copyfile|copy2|move)\("
)

PERL_WRITE_PATTERNS=(
  "open[[:space:]]*\(?[^;)]*['\"][[:space:]]*(>|\+<)"
  "->(spew|edit|append)[a-z_]*\("
  "rename[[:space:]]*\("
  "File::Copy"
)

REASON="Inline scripts that write files are blocked (python -c/heredoc with file writes, perl -i, perl -e with a write-mode open). Never edit files via inline Python/Perl or sed/regex rewrites; use the Read/Edit/Write tools, which anchor changes to the file's actual current content."

block() {
  echo "{\"decision\": \"block\", \"reason\": \"$REASON\"}"
  exit 0
}

matches_any() {
  local text="$1"; shift
  for pattern in "$@"; do
    if echo "$text" | grep -qE -- "$pattern"; then
      return 0
    fi
  done
  return 1
}

INPUT=$(cat)
COMMAND=$(echo "$INPUT" | jq -r '.tool_input.command // empty')

if [[ -z "$COMMAND" ]]; then
  exit 0
fi

if echo "$COMMAND" | grep -qE "$INLINE_PYTHON"; then
  # Writing to stdout/stderr is fine.
  STRIPPED=$(echo "$COMMAND" | sed -E 's/sys\.(stdout|stderr)\.write\(//g')
  matches_any "$STRIPPED" "${PYTHON_WRITE_PATTERNS[@]}" && block
fi

if echo "$COMMAND" | grep -qE "$PERL_INVOCATION"; then
  # Strip quoted script bodies so a regex like s/-i// isn't mistaken for a flag.
  UNQUOTED=$(echo "$COMMAND" | sed -E "s/'[^']*'//g; s/\"[^\"]*\"//g")
  if echo "$UNQUOTED" | grep -oE "${PERL_INVOCATION}[^|;&]*" | grep -qE "$PERL_IN_PLACE_FLAG"; then
    block
  fi
  matches_any "$COMMAND" "${PERL_WRITE_PATTERNS[@]}" && block
fi

exit 0
