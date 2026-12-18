# agent-plugins

Skills for Claude Code, organized as separate plugins.

## Install

```
/plugin marketplace add justincampbell/agent-plugins
```

### Developer Workflow

```
/plugin install justincampbell@justincampbell-agent-plugins
```

- `/justincampbell:local-review` — Launch a local diff review UI ([difit](https://github.com/yoshiko-pg/difit)) and address review comments
- `/justincampbell:open-pull-request` — Open a pull request with proper git workflow conventions
- `/justincampbell:issues` — Record ideas/bugs as GitHub issues and start work on them
- `/justincampbell:tmux-fork` — Fork the current conversation into a new tmux pane or window
- `/justincampbell:markdown` — Hand off a list to vim for review, then read back your edits

### Codex

```
/plugin install codex@justincampbell-agent-plugins
```

- `/codex:codex-review` — Get a second-opinion review from the Codex CLI, then verify its findings

### Clear Git Lock

```
/plugin install clear-git-lock@justincampbell-agent-plugins
```

Intercepts `rm` commands targeting `index.lock` and runs `clear-git-lock` automatically instead.

### Agent Mode

```
/plugin install agent-mode@justincampbell-agent-plugins
```

Modes for agents that are saved per folder and last across sessions. The first one is `pr`, for how sessions handle pull requests:

| Mode | What sessions do | What's left to you |
|---|---|---|
| `none` | Push the branch | Open the pull request |
| `manual` (default) | Open a draft with an empty description or the unchanged template | Write the description, approve marking it ready |
| `draft` | Open a draft and write its description | Approve marking it ready |
| `auto` | Write the description and mark it ready | Merge |

Each new session is told the rule for its folder, and a hook blocks `gh` commands that break it. The mode is read on every command, so a change applies to running sessions too.

```
/agent-mode set pr draft            # for this folder: in a repo, its top; in a worktree, just that worktree
/agent-mode set pr manual --repo    # for the current repo and all its worktrees
/agent-mode set pr auto --org       # for the folder holding the current repo
/agent-mode set pr none --home      # for your home folder and everything below it
/agent-mode get pr                  # the mode here
/agent-mode where pr                # which folder it comes from
/agent-mode                         # list every saved mode
```

The `refocus` key turns [refocus](https://github.com/justincampbell/refocus) off for a folder, so sessions there ask in chat instead of filing refocus asks:

```
/agent-mode set refocus off --repo
```

It applies when a session starts (and again when one resumes), using `refocus mode off --session`. Running sessions keep their setting; `/refocus off` changes one session.

The most specific folder wins. A git worktree uses its own mode when it has one, and otherwise follows its main clone. Modes are saved in `${XDG_CONFIG_HOME:-~/.config}/agent-mode/modes`, one line per folder and key. Any key can be saved, so a new mode only needs a hook that checks `agent-mode get <key>`.

Sessions can run `agent-mode` as a command. To use it in your own shell, link it onto your `PATH`:

```
ln -s ~/.claude/plugins/marketplaces/justincampbell-agent-plugins/plugins/agent-mode/bin/agent-mode ~/.local/bin/agent-mode
```

Requires `jq` and `python3`.

### Hardware / Embedded

```
/plugin install hardware@justincampbell-agent-plugins
```

- `/hardware:esp32` — Develop, build, flash, and monitor ESP32 projects using ESP-IDF
- `/hardware:rp2040` — Develop, build, flash, and monitor RP2040 projects using the Pico SDK
- `/hardware:atopile` — Design electronic schematics and PCBs using atopile (hardware-as-code)

### Hooks

```
/plugin install github-block-comments@justincampbell-agent-plugins
/plugin install block-inline-edits@justincampbell-agent-plugins
```

- `github-block-comments` — Block unsolicited GitHub comments/reviews via `gh` CLI or GraphQL
- `block-inline-edits` — Block inline Python (`python -c`, `python - <<EOF`) and Perl (`perl -pi -e`, `perl -e` with a write-mode `open`) that write files; use Read/Edit/Write instead
