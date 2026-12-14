---
name: pr-mode
description: Show or set how Claude sessions handle pull requests (none, manual, draft, auto). The setting lasts across sessions.
argument-hint: "[none|manual|draft|auto]"
disable-model-invocation: true
allowed-tools: Bash("${CLAUDE_PLUGIN_ROOT}/bin/pr-mode" *)
---

The user ran `/pr-mode $ARGUMENTS`. It printed:

!`"${CLAUDE_PLUGIN_ROOT}/bin/pr-mode" $ARGUMENTS`

Tell the user the current mode and what it means in one or two sentences. If the mode changed, follow the new rule from here on; it replaces any earlier pull request mode in this conversation. Don't do anything else.
