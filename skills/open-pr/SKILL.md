---
name: open-pr
description: Commit any pending changes, push the branch, and open a GitHub pull request (English title, Spanish body), run by the git-ops subagent on haiku.
context: fork
agent: git-ops
model: haiku
disable-model-invocation: true
license: MIT
metadata:
  author: momotombo
  version: "1.1.0"
argument-hint: "[optional: target branch, ticket, or context for the description]"
---

> Codex: spawn the `git-ops` custom agent by name and give it these steps.

Open a pull request for the work in the git repository at the current working directory.

User note (may be empty): $ARGUMENTS

1. Follow the **Before committing** and **Branches** sections of the `git-conventions` skill, create the branch if you are on `develop`, and also check `git remote -v` and `git ls-remote --heads origin`.
2. Commit pending changes that belong to this work as its **Commits** section defines.
3. Read the full branch diff against the target that its **Pull requests** section picks. A target in the user note overrides it.
4. Run the project's full check (`**Check:**` in `AGENTS.md`, or the `check` script). If it fails, stop and report the output instead of opening the PR. If the project has none, say so.
5. Push with `git push -u origin <branch>`, never force.
6. Run `gh pr create` with the title and body exactly as the **Pull requests** section defines them. If an open PR already exists for the branch, update it with `gh pr edit` instead.

Return the PR URL, the commits included, and the validation results.
