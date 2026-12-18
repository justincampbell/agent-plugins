---
name: agent-mode
description: Show or set folder-scoped modes for agents, such as the pull request mode (none, manual, draft, auto). Modes last across sessions.
argument-hint: "[get KEY | set KEY VALUE [--here|--repo|--org|--home|--dir DIR] | unset KEY [same scopes]]"
disable-model-invocation: true
allowed-tools: Bash(${CLAUDE_PLUGIN_ROOT}/bin/agent-mode *)
---

The user ran `/agent-mode $ARGUMENTS`. It printed:

!`"${CLAUDE_PLUGIN_ROOT}/bin/agent-mode" $ARGUMENTS 2>&1`

Tell the user in one or two sentences what changed or what is set, naming the folder it was saved in. With no scope, `set` and `unset` use this folder (inside a repo, the top of its working folder, so a worktree itself), not the home folder. The `pr` key is the pull request mode: none (push the branch only), manual (draft with no description; the user writes it), draft (draft with a description you write) or auto (write it and mark it ready). The `refocus` key is `on` or `off`: off turns refocus off for new sessions in that folder, so they ask in chat; running sessions keep theirs until they restart or the user runs `/refocus off`. If a mode for this folder changed, follow it from here on; it replaces any earlier mode in this conversation. Don't do anything else.
