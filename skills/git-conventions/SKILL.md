---
name: git-conventions
description: How Momotombo repositories stage, commit, branch, push, and open pull requests - English Conventional Commits, Git Flow branches, and PRs with an English title and a Spanish body. Use when committing, creating a branch, pushing, or opening or editing a pull request.
license: MIT
metadata:
  author: momotombodevs
  version: "1.1.0"
---

# Git conventions

## Before committing

1. Run `git status --short`, `git branch --show-current`, and `git diff` / `git diff --cached` to see what is actually changing.
2. Stage only the paths that belong to the requested change, listing each path explicitly. Never use `git add -A` or `git add .` when unrelated or untracked files are present.
3. Never commit secrets, `.env*`, credentials, tokens, or database dumps. If one is staged, unstage it and report it.
4. If the branch doesn't match the change (it is `main` or `master`, or its commits are about something else), create the right branch from the base branch first.

## Commits

- Conventional Commits in English: `type(scope): imperative summary`, ≤ 72 chars, lowercase after the colon, no trailing period. Imperative, present tense (`add`, not `added`), specific (never `fix bug` or `changes`).
- Types: `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`, `ci`, `chore`, `revert`. The scope is optional and short (`auth`, `api`, `ui`, `deps`).
- Never translate code identifiers, branch names, commit prefixes, or technical terms.
- Breaking change: `!` after the type or scope (`feat(api)!: remove v1 endpoints`) and a `BREAKING CHANGE:` paragraph in the body.
- One logical change per commit. If the diff mixes intents, propose separate commits and make them in order.
- Add a body only when the why is not obvious from the diff. Pass a multi-line message through a file outside the repository (`git commit -F <file>`), so the shell never expands backticks or `$(...)` in it.
- Never use `--no-verify`, `--no-gpg-sign`, `--amend` on pushed commits, force-push, or destructive cleanup (`reset --hard`, `clean -fd` on the whole tree) unless the user explicitly asked for it.
- If a hook fails, report the output. Do not bypass it.

## Branches

- Never commit or merge on `main`. Local commits and merges on `develop` are fine for a small change; its remote is only updated through a PR, so for a PR from `develop` create the branch first. Everything else gets a branch, following Git Flow: `feature/*`, `bugfix/*`, `hotfix/*`, `chore/*`, `docs/*`, `refactor/*`.
- Derive the commit type from what the diff does (`feat`, `fix`, `refactor`, `perf`, `test`, `docs`, `chore`); the branch prefix is only a hint. The PR type is the type of its main change.

## Pull requests (`gh pr create`)

- Target: `feature/*`, `bugfix/*`, `chore/*`, `docs/*`, `refactor/*` → `develop` when it exists, otherwise the default branch. `release/*` and `hotfix/*` → `main`.
- **Title in English**, same format as a commit subject, even when the conversation is in Spanish. Back-merges use `chore: merge main into develop`; releases use `release: vX.Y.Z`. Add a ticket reference at the end only if the team uses them: `feat(auth): add google sign-in (#123)`.
- One logical change per PR. If the title needs "and", propose splitting it.
- If an existing PR's title is in Spanish or breaks the format, fix it with `gh pr edit --title`.
- **Body in Spanish**, using this structure, passed with `--body-file <file>` from outside the repository. Drop sections that have no content:

```md
## Problema
<Qué estaba mal, faltaba o se mejora.>

## Cambios
- <Cambio de comportamiento o contrato>

## Validación
- [x] `<comando ejecutado>` — <resultado>
- [ ] `<comando no ejecutado>` — <motivo>

## Riesgo y rollback
- Riesgo: <bajo|medio|alto y alcance>
- Rollback: <cómo revertir>
```

- Mark only the checks you actually saw pass. Never invent test results, ticket IDs, or screenshots.
- Push with `git push -u origin <branch>` (no force) before creating the PR.
- Only create, edit, merge, or comment on a PR when the request asks for it. If asked only for a message, return the text.

## Stacked pull requests

For a plan with several phases: one branch and one PR per phase, each on top of the previous one.

- Branch each phase from the previous phase's branch (`git switch -c feature/orders-2-api feature/orders-1-schema`), numbered in merge order. The first one starts from the usual base branch.
- A request that asks for PRs or a stack approves pushing these branches and opening their PRs. Without it, keep the branches local and ask once, at the end. Merging always needs the user's explicit yes.
- Push in order and open each PR with `--base <previous branch>`, so it shows only its own phase. Start each body with one line: `PR 2 de 4. Va después de #12.`
- Fix a problem in the branch that introduced it, then carry it up with `git merge <lower branch>` into each branch above. Never rebase a pushed branch: it needs a force-push.
- Merge from the bottom up. Point the next PR at the base branch (`gh pr edit <n> --base <base>`) before deleting the branch it was based on, or GitHub closes it. After a squash merge, merge the updated base branch into the next one first.
