---
name: open-pull-request
description: Create, watch, and shepherd a pull request through CI and code review. Use when the user wants to open a PR, wait for CI, address review feedback, or run a pre-merge checklist.
---

# Open Pull Request

Handles the full pull request lifecycle — creation, CI watching, addressing feedback, and pre-merge checks. Works in any repo.

## Triage first

Before acting, do two things:

**1. Scan your available skills list for project-specific PR tooling.** Look for any skill whose name or description mentions: `pull-request`, `pr`, `checklist`, `watch-pr`, `open-pr`, `review`, `ci`, `failed-ci`. These are almost always more accurate than the generic fallbacks below. If one exists that fits the current task, invoke it — do not fall back to the generic instructions until you've confirmed no matching skill is available. This is the single most common way this skill goes wrong: a project provides a checklist or CI helper skill, and the generic path runs instead.

**2. Check current PR state** so you don't re-run finished work or skip needed work. The sections below are **not** sequential phases — pick whichever apply right now.

```bash
gh pr view --json state,isDraft,mergeable,statusCheckRollup,reviewDecision,comments 2>/dev/null
git status
git log origin/main..HEAD --oneline
```

## Create a draft PR (only if no PR exists for this branch)

If the session has a "Pull request mode" rule (from the `pr-mode` or `agent-mode` plugin), it wins over the steps below: it decides whether to open the PR at all and who writes the body.

1. **Commit staged changes.** If there are staged changes, commit with a message matching the repo's style. If there are unstaged changes, ask the user what to do before proceeding.
2. **Rebase on `origin/main`.**
   ```bash
   git fetch origin main
   git rebase origin/main
   ```
   Resolve any conflicts yourself and continue the rebase — don't prompt the user.
3. **Push.** `git push -u origin HEAD` for a new branch.
4. **Create draft PR.** `gh pr create --draft` with:
   - **Title:** concise, human-readable, derived from the user's request or the changes. Do not include ticket IDs that auto-link from the branch name.
   - **Body:** if `.github/pull_request_template.md` exists, use it as-is:
     - Preserve **every** checklist item, section header, and ordering exactly.
     - Fill the Description with 1–2 factual sentences.
     - Check boxes that match the diff (migrations, UI, tests, etc.).
   - If no template exists, use:
     ```markdown
     ## Summary
     - Brief description of changes

     ## Test plan
     - How to verify the changes work
     ```
   - No marketing language, no customer-impact statements, no "Generated with Claude Code" footer.
5. **Apply labels and reviewers immediately — do not wait for CI.** If a project checklist skill auto-fixes labels or reviewers (e.g. `pull-request-checklist`), run it once right now; its CI, Greptile, and draft items will just report pending, which is expected. Otherwise add any repo-required labels with `gh pr edit --add-label`.
6. **Open in browser.** `gh pr view --web` and return the URL. Be succinct.

## Watch CI and reviews

Prefer the `gh-watch:watch-pr` skill — it runs in the background, emits JSON events, and exits on configurable conditions. Install if missing:

```bash
gh extension install justincampbell/gh-watch
```

Common invocations:

```bash
gh watch pr --exit-on ci-passed --exit-on ci-failed    # wait for CI to settle
gh watch pr --exit-on review-submitted                 # wait for a review
gh watch pr --exit                                     # exit on any change
```

Events to react to: `ci-passed`, `ci-failed`, `review-submitted`, `comment-added`, `merge-conflict-changed`, `pr-merged`, `pr-closed`.

Fallbacks when `gh-watch` isn't available:
- `gh pr checks --watch` (blocks until CI completes)
- `/loop 1m` polling with `gh pr checks`

## Address feedback

Fetch unresolved comments and reviews. Resolve owner/repo/number with `gh pr view --json url,number` first.

```bash
gh api repos/{owner}/{repo}/pulls/{number}/comments
gh api repos/{owner}/{repo}/pulls/{number}/reviews
```

For each unresolved thread:
1. Read the comment and understand what's asked.
2. Make the change.
3. Commit with a descriptive message, or amend the relevant commit — don't create throwaway "fix lint" commits when amending is cleaner.
4. Resolve the thread if the API allows.

**On CI failures:** pull the failing logs with `gh run view --log-failed` (or a repo-provided helper, if one exists). Diagnose, fix, commit.

**On merge conflicts:**

```bash
git fetch origin main
git rebase origin/main
# resolve conflicts
git rebase --continue
git push --force-with-lease
```

Always `--force-with-lease`, **never** `--force`. Always rebase on `origin/main`, never merge.

## Mark ready for review

Only when CI is green and there are no unresolved comments:

```bash
gh pr ready
```

## Pre-merge checklist

**First, check for a project-specific checklist skill** (name contains `checklist`, `pre-merge`, or similar). If one exists, use it instead of this generic list — project checklists usually encode conventions (labels, required reviews, deploy gates) that the generic list will miss. Labels should already be on the PR from creation; this is a re-check, not the first time they get applied.

If no project checklist exists, verify and report each item as done or outstanding. Do not auto-merge unless the user asks.

- [ ] CI all green — `gh pr checks`
- [ ] Review approved — `gh pr view --json reviewDecision`
- [ ] No merge conflicts — `gh pr view --json mergeable`
- [ ] No unresolved review threads
- [ ] Required labels present (project-specific — check repo conventions)
- [ ] PR body still reflects the final state of the branch

## Common issues

**Missing PR template:** Use the simple Summary / Test plan format above.

**`gh pr view` returns nothing:** No PR exists for this branch — go to the create section.
