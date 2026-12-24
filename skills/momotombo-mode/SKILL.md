---
name: momotombo-mode
description: Playbooks for large work in a Momotombo project. Use for a big feature (three or more slices or phases), a data or schema migration, autonomous work ("run until done"), setting up a project's checks, or when the user asks for momotombo-mode. Not for a bug, a small feature, one screen, a question, or a commit.
license: MIT
metadata:
  author: momotombodevs
  version: "5.1.0"
  adapted-from: https://github.com/cursor/plugins/tree/main/pstack (MIT), https://github.com/addyosmani/agent-skills (MIT)
---

# Momotombo mode

Say the goal and the smallest change that meets it in one line, pick the playbook, and proceed. Read a file below only when its row applies.

| File | When |
|---|---|
| `playbooks/big-feature.md` | Three or more slices, a new data model, a migration, or a plan with phases |
| `playbooks/ui.md` | The screens of a big feature, or any screen when the user asks for this mode |
| `playbooks/autonomous-run.md` | "Run until done", "I'm going to bed", `/goal` |
| `playbooks/parallel.md` | Independent tasks on disjoint files; lead mode for audits and large refactors |
| `playbooks/integrate.md` | The work is verified and goes to a PR, or the user asks for a merge |
| `playbooks/production-ready.md` | Only from `playbooks/integrate.md` |
| `playbooks/heavy-work.md` | Local session, before a build, a simulator, a full suite, or several agents |
| `playbooks/setup-kitchen.md` | The project lacks its checks, or the same mistake was corrected twice |
| `principles/architecture.md` | Before deciding where code goes, or replacing something with callers |
| `principles/quality.md` | Before writing tests, debugging, or when a check fails |
| `principles/use-the-ecosystem.md` | Before writing a helper or control, or adding a package. Options by stack: `catalog.md` |

Kitchens hold each stack's lint, analysis, and check commands. Read Setup only when setting up the project; while coding, read just the sections after Setup in the kitchen of the stack you touch: `kitchens/laravel.md`, `kitchens/php.md`, `kitchens/react.md`, `kitchens/expo.md`, `kitchens/go.md`, `kitchens/rust.md`, `kitchens/android.md`, `kitchens/ios.md`.

## Always

- Read the rules in `.ai/rules/index.md` (Laravel Boost) that match the files you'll touch, and only the `docs/` that the project's `AGENTS.md` maps for the task.
- You write the code in this session. Subagents start cold: use `analyst` for bulk reading and `worker` for parallel tasks, nothing else outside the playbooks. Their findings are input, not orders.
- Run the fast check while working. The full check runs only in `playbooks/integrate.md`, in the background.
- Format the files you changed with the project's formatter before the check.

**Reply:** the global closing message, with the evidence for each claim, or labeled as not verified. No menus of options for work the user already asked for.
