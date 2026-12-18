---
name: codex-review
description: "Get a second-opinion code review from OpenAI's Codex CLI (`codex review`) on uncommitted changes, a branch, or a commit, then verify its findings before reporting them. Use when the user types /codex-review, says \"have codex review this\", \"codex review\", \"get a second opinion on this diff\", \"ask codex to look at my changes\", or wants an outside review before committing or opening a PR."
---

# codex-review

`codex` (the OpenAI Codex CLI, logged in) has a non-interactive `review`
subcommand. It explores the repo on its own (reads docs, runs throwaway
scripts), then prints prioritized findings with `file:line` ranges. The model
and reasoning effort come from the user's Codex configuration.

If `command -v codex` fails, tell the user to install the Codex CLI and log in,
and stop.

## Pick the target

Run from the repo or worktree root: codex reviews the current directory. The
target goes after `review`:

| Want to review | Target |
|---|---|
| Working tree (staged, unstaged and untracked) | `--uncommitted` |
| Current branch against its base | `--base origin/<base>` |
| One commit | `--commit <sha>` |
| Anything, with a specific focus | `"<instructions>"` |

For a branch, `git fetch origin <base>` first and pass `origin/<base>`: a
local base branch may be stale. The base is `main` in most repos and `master`
in some; for a PR, `gh pr view --json baseRefName -q .baseRefName` says which.
`--base` diffs the merge base against the working tree, so uncommitted edits
are reviewed too: for the branch alone, review a clean worktree.

A target flag and a prompt can't be combined: `--commit X "focus on Y"` is an
error. For a focused review, drop the flag and name the target in the prompt:
`"Review the changes introduced by commit abc123 (git show abc123). Focus only
on failure modes that would stop alerts from firing."` A prompt of `-` reads
the instructions from stdin.

## Run it

Write the output to the session's scratchpad (outside the worktree, so the
files aren't reviewed themselves):

```bash
out="<scratchpad>/codex-review"
codex --sandbox read-only review --base origin/main > "$out.md" 2> "$out.log"
echo "exit $?"
```

- **Always pass `--sandbox read-only`**, before `review`. Without it, codex can
  write in the worktree, and the worktree may belong to another session.
- **It takes minutes,** more for a big branch. Run it with `run_in_background`
  and keep working; you're told when it exits.
- **stdout is the review; stderr is progress and diagnostics,** hundreds of
  lines of its exploration. Read the log when a finding looks wrong, or to see
  what it tested.
- **Check the exit status.** A bad argument exits 2 and a startup failure
  exits 1, both with empty stdout: report the error from the log, never "no
  findings". Empty or cut-off output is inconclusive too.
- For a deeper pass, raise the effort:
  `codex -c model_reasoning_effort=high --sandbox read-only review ...`

## Output shape

```
<one-paragraph summary>

Full review comments:

- [P1] <title> — /abs/path/file.go:39-41
  <explanation with a concrete failure scenario>
```

The heading is "Review comment:" when there is only one, and with no findings
it prints only the summary. The priority (P1 urgent, P2 normal, P3 minor) says
how much it matters if true, not how likely it is to be true.

## Run what it asks for

Codex can't run the repo's build or tests from a read-only sandbox, and often
doesn't have the repo's toolchain on its PATH. So you run the commands, and
the review session continues with the results:

1. The log's header has `session id: <id>`.
2. Ask it what to run. `-s` and `-o` go before `resume`:
   `codex exec -s read-only -o "$out.reply.md" resume <id> "List the exact commands that would confirm or refute each finding, one per line."`
3. Run them yourself, in the repo's own environment and under your own
   permissions.
4. Resume again with the results, and ask which findings it withdraws and
   which still stand.

A resume keeps everything it already read, and takes about half a minute.
Don't give codex a writable sandbox to run them itself: it would run
unchecked commands in a worktree that may belong to another session.

## Verify, then report

Treat codex like any subagent: **read the cited lines before relaying a
finding**, and mark each one confirmed or doubtful, with why. Reading isn't
proof of everything: a claim that code doesn't compile, or that a test fails,
is confirmed only by building or running it, because language versions change
what compiles. Its findings are
usually concrete, but it reads the *current* working tree for context: when
reviewing an old commit, check whether a later commit already fixed it.

Report each finding as: what's wrong, `file:line`, confirmed or doubtful, and
the fix you'd suggest. **Don't apply fixes unless the user asks**: the review
is input to their decision.
