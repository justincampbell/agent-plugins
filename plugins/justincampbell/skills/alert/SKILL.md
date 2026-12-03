---
name: alert
description: Loudly alert the user on macOS — Notification Center banner + spoken message + sound. Use when the user asks you to notify, alert, or interrupt them about an event (e.g. "alert me if CI fails", "loudly tell me when it's done").
args: "<message>"
---

# alert

Fire a noticeable macOS alert so the user looks up from whatever they're doing. Runs three things together: a Notification Center banner, a spoken message, and a sound.

## When to use

- The user explicitly asks to be alerted/notified ("alert me loudly when X", "let me know if Y fails").
- A long-running watch hits a terminal state the user cares about (CI failed, deploy broken, background agent needs a decision).

Don't use for routine status updates — only when something genuinely warrants pulling the user's attention back.

## Usage

Single argument: the message to announce. Keep it under ~60 characters so the banner and TTS both read cleanly.

```
/alert CI failed on the main merge commit
```

## Implementation

Run all three in one bash call so they fire together. The `say` and `afplay` commands run in parallel (afplay backgrounded) so the sound doesn't wait for speech.

```bash
MESSAGE="<message>"
osascript -e "display notification \"$MESSAGE\" with title \"Claude Code\" sound name \"Glass\""
afplay /System/Library/Sounds/Glass.aiff &
say -v Samantha "$MESSAGE"
wait
```

Notes:
- Escape any double quotes in `$MESSAGE` before passing to osascript.
- If the user is on a non-macOS system, this skill won't work — fall back to plain text output.
- Sound file is `/System/Library/Sounds/Glass.aiff`. Other options: `Ping.aiff`, `Sosumi.aiff`, `Funk.aiff`.

## After firing

Briefly tell the user what you alerted about, in text. They may have muted the speakers.
