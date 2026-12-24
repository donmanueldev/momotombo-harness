# Pull requests

Create, edit, or comment on a PR only when the request asks for it. Asking for PRs or a stack approves pushing those branches and opening the PRs; merging always needs the user's explicit yes.

- **Target**: `develop` when it exists, otherwise the default branch. `release/*` and `hotfix/*` go to `main`.
- **Title in English**, in the format of a commit subject, even when the conversation is in Spanish. If it needs "and", propose splitting the PR. Back-merges use `chore: merge main into develop`; releases use `release: vX.Y.Z`.
- Push with `git push -u origin <branch>` first, never force.
- **Body in Spanish**, passed with `--body-file <file>` from outside the repository. Drop the sections with no content:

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

- Never translate code identifiers, branch names, commit prefixes, or technical terms.
- Mark only the checks you saw pass. Never invent results, ticket IDs, or screenshots.

## Stacked pull requests

One branch and one PR per phase, each on top of the previous one.

- Name them in merge order (`feature/orders-1-schema`, `feature/orders-2-api`) and create each from the one before it.
- Without a request for PRs, keep the branches local and ask once, at the end.
- Push in order and open each PR with `--base <previous branch>`. Start each body with `PR 2 de 4. Va después de #12.`
- Fix a problem in the branch that introduced it, then carry it up with `git merge <lower branch>`. Never rebase a pushed branch: it needs a force-push.
- Merge from the bottom up. Point the next PR at the base branch (`gh pr edit <n> --base <base>`) before deleting the branch it was based on, or GitHub closes it. After a squash merge, merge the updated base branch into the next one first.
