---
name: ship-pull-request
description: Mark the current branch's pull request ready for review and enable auto-merge (squash). Opens the PR first if one doesn't exist yet. Use when the user says "ship it", "mark ready and auto merge", "set auto merge", "ready and automerge", or "mark ready".
---

# Ship Pull Request

The explicit "yes, send it" action: promote a draft PR to ready and turn on auto-merge so GitHub merges it once CI is green and reviews approve. This is the authorization step the other PR skills (`open-pull-request`, `watch-pull-request`, project checklists) deliberately refuse to take on their own — only run it when the user has clearly asked to ship.

If the available-skills list has an org- or project-specific skill for shipping PRs in this repo, use it instead. Those usually add required labels or a bot review first.

## 1. Find the PR

```bash
gh pr view --json number,state,isDraft,url,mergeStateStatus 2>/dev/null
```

- **No PR for this branch** (command returns nothing) → go to *Open it first*.
- **State is `MERGED` or `CLOSED`** → nothing to do; report and stop.
- Otherwise note the number and whether it's still a draft.

## Open it first (only if no PR exists)

Don't hand-roll the PR. Use a dedicated open-PR skill so the title/body/template conventions are honored:

1. **Prefer a project-specific skill** if the available-skills list has one (name contains `open-pr`, `open-pull-request`, `pull-request`).
2. Otherwise invoke the sibling `open-pull-request` skill to create the draft PR.

Once the PR exists, re-run the `gh pr view` above and continue.

## 2. Honor any inline variants

The user's phrasing may ask for more than the default. Do these *before* enabling auto-merge:

- **"rebase" / "rebase first"** → `git fetch origin main && git rebase origin/main`, resolve conflicts yourself, then `git push --force-with-lease`.
- **"request review from X"** → `gh pr edit <PR> --add-reviewer X`.
- **"set auto merge" with no mention of ready** → skip the ready step below if the PR is already non-draft.

## 3. Mark ready

Only if the PR is currently a draft:

```bash
gh pr ready <PR>
```

## 4. Enable auto-merge

```bash
gh pr merge <PR> --auto --squash
```

- `--squash` is the default merge method. Only use `--merge` or `--rebase` if the user or repo requires it.
- Add `--delete-branch` only if the user asks — and **never in a git worktree**, since deleting the checked-out branch breaks the worktree.
- In merge-queue repos this enqueues the PR; that's expected.

Chaining steps 3–4 is fine: `gh pr ready <PR> && gh pr merge <PR> --auto --squash`.

## 5. Report

Print the final state and URL, succinctly:

```bash
gh pr view <PR> --json url,state,isDraft,autoMergeRequest \
  --jq '.url, ("draft=" + (.isDraft|tostring)), ("auto_merge=" + ((.autoMergeRequest != null)|tostring))'
```

## Common issues

- **"Pull request is not mergeable" / auto-merge not allowed:** the repo may not have auto-merge enabled, or branch protection lacks required checks. Report the error; don't force a direct merge unless the user asks.
- **Draft can't be merged:** make sure step 3 ran — auto-merge can be set on a draft but won't trigger until it's marked ready.
- **`gh pr view` returns nothing:** no PR exists for this branch — go to *Open it first*.
