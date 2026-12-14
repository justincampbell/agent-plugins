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

### Clear Git Lock

```
/plugin install clear-git-lock@justincampbell-agent-plugins
```

Intercepts `rm` commands targeting `index.lock` and runs `clear-git-lock` automatically instead.

### Pull Request Mode

```
/plugin install pr-mode@justincampbell-agent-plugins
```

One lasting setting for how every session handles pull requests. Show it with `/pr-mode`, set it with `/pr-mode <mode>`:

| Mode | What sessions do | What's left to you |
|---|---|---|
| `none` | Push the branch | Open the pull request |
| `manual` (default) | Open a draft with an empty description or the unchanged template | Write the description, approve marking it ready |
| `draft` | Open a draft and write its description | Approve marking it ready |
| `auto` | Write the description and mark it ready | Merge |

Each new session is told the current rule, and a hook blocks `gh` commands that break it. The mode is read on every command, so a change applies to running sessions too. It's saved in `${XDG_STATE_HOME:-~/.local/state}/claude/pr-mode`, separately on each machine.

Sessions can run `pr-mode` as a command. To use it in your own shell, link it onto your `PATH`:

```
ln -s ~/.claude/plugins/marketplaces/justincampbell-agent-plugins/plugins/pr-mode/bin/pr-mode ~/.local/bin/pr-mode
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
