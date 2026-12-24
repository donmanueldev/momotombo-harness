---
name: open-pr
description: Commit pending changes, run the full check, push, and open a pull request on the git-ops subagent. Only the user starts it.
context: fork
agent: git-ops
model: haiku
disable-model-invocation: true
license: MIT
metadata:
  author: momotombodevs
  version: "2.0.0"
argument-hint: "[optional: target branch, ticket, or context for the description]"
---

> Codex: spawn the `git-ops` custom agent by name and give it these steps.

Open a pull request for the work in this repository, following the `git-conventions` skill and its `references/pull-requests.md`. User note (may be empty): $ARGUMENTS

1. Commit the pending changes that belong to this work. On `main`, `master`, or `develop`, create the branch first.
2. Run the project's full check (`**Check:**` in `AGENTS.md`, or the `check` script). If it fails, stop and report the output instead of opening the PR. If the project has none, say so.
3. Read the whole branch diff against the target. A target in the user note wins.
4. Push, then `gh pr create`. If the branch already has an open PR, update it with `gh pr edit`.

Return the PR URL, the commits, and the check result.
