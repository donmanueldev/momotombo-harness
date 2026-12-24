---
name: commit
description: Commit the current changes on the git-ops subagent. Does not push. Only the user starts it.
context: fork
agent: git-ops
model: haiku
disable-model-invocation: true
license: MIT
metadata:
  author: momotombodevs
  version: "2.0.0"
argument-hint: "[optional note: scope, ticket, or what to include]"
---

> Codex: spawn the `git-ops` custom agent by name and give it these steps.

Commit the current changes in this repository, following the `git-conventions` skill. User note (may be empty): $ARGUMENTS

1. Read `git status --short`, the branch, and the diff. Create the right branch if you are on `main` or `master`, and stop if the branch is about something else.
2. Make one commit per logical change, staging explicit paths.
3. Do not push.

Return the commits (hash and subject) and the files left uncommitted, with the reason.
