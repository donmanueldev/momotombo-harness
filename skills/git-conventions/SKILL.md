---
name: git-conventions
description: Momotombo's format for commits, branches, and pull requests. Use when committing, creating a branch, pushing, or opening or editing a pull request. Not for reading history or resolving conflicts.
license: MIT
metadata:
  author: momotombodevs
  version: "2.1.0"
---

# Git conventions

Opening or editing a pull request, or stacking several? Read `references/pull-requests.md` first.

## Before committing

- Stage explicit paths that belong to the change. Never `git add -A` or `git add .` when unrelated or untracked files are present.
- Never commit secrets, `.env*`, or database dumps. If one is staged, unstage it and report it.
- If the branch is `main` or `master`, or its commits are about something else, create the right branch from the base branch first.

## Commits

- Conventional Commits in English: `type(scope): imperative summary`, at most 72 characters, lowercase after the colon, no trailing period. The scope is optional and short (`auth`, `api`, `ui`, `deps`).
- Types: `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`, `ci`, `chore`, `revert`. The type comes from the diff, not from the branch prefix.
- Specific, never `fix bug` or `changes`. A breaking change takes `!` and a `BREAKING CHANGE:` paragraph.
- One logical change per commit. If the diff mixes intents, make separate commits in order.
- A body only when the why isn't obvious from the diff. Pass a multi-line message from a file outside the repository (`git commit -F <file>`), so the shell never expands backticks or `$(...)` in it.
- If a hook fails, report its output. Never skip it, amend a pushed commit, or force-push.

## Branches

- Git Flow: `feature/*`, `bugfix/*`, `hotfix/*`, `refactor/*`, `chore/*`, `docs/*`.
- Never commit or merge on `main`. Local commits and merges on `develop` are fine for a small change. Its remote is only updated through a PR, so for a PR from `develop` create the branch first.
