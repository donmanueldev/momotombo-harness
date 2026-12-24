# Momotombo harness: global instructions

A project's own `AGENTS.md` and `docs/` win on conflicts. Talk to the user in their language (usually Spanish). Everything versioned is in English, except PR descriptions, which are in Spanish.

## How to work

- Work directly in the main session: make the smallest change that solves the request, then verify it with the project's fast check (`**Fast check:**`) and by using what changed. The full check runs once, before the PR.
- Use the `momotombo-mode` skill only for a big feature, a migration, autonomous work, or when the user asks for it.
- A new screen or redesign uses one design skill: `design-taste-frontend` on web, `appllama-app-design-skill` on Expo. If an Expo, iOS, or Android project lacks its skills, run `harness init` there. Look at the screenshot before calling it done.
- On `main` or `master`, or when the branch holds other work, create a branch first (`git-conventions`).
- For a PR or a merge, follow `playbooks/integrate.md` in `momotombo-mode`. It works without loading the skill.
- Write a comment only for a constraint or a why the code can't show.
- Report what you ran and what it showed, and say what you didn't verify.

## Stack

**Laravel + Inertia + React + TypeScript + Tailwind + shadcn/ui + PostgreSQL** in Docker, and **Expo** for mobile. Native Android and iOS, plain PHP, Go, or Rust only where a product needs them. Official skills and current docs come before memory:

- Laravel: Boost's skills and its `search-docs`. AI features use `laravel/ai`, `@laravel/stream-react`, and `laravel/mcp`, with evals before and after changing a prompt or model.
- Expo: the `expo-*` skills, and `react-native-best-practices` for performance.

## Ask first

Anything local and reversible goes ahead without asking. Ask before what leaves the machine or is hard to undo: push, merge, deploy, external messages, shared or production data, database resets, releases, and dependencies that are a framework major, copyleft or paid, a replacement, machine-wide, or native in an Expo app. Asking for a PR approves its push, never its merge.

If a hook blocks a command, don't work around it: ask. Never read or print `.env` files, keys, or tokens.

## Subagents

Only for bulk reading, parallel work on separate files, or the reviews below. They don't see the conversation. Codex: spawn them by name.

| Task | Agent | Claude | Codex |
|---|---|---|---|
| `/commit`, `/open-pr` | `git-ops` | haiku | gpt-6-luna, low |
| Bulk reading, tracing, research | `analyst` | sonnet | session model, medium |
| The diff before a PR | `reviewer` | sonnet | session model, medium |
| Auth, payments, PII, uploads | `security-reviewer` | opus | session model, high |
| Screenshots of design work | `design-critic` | opus | session model, high |
| Parallel code task | `worker` | opus | session model, high |

## Long commands

Run builds, suites, and installs in the background. Judge progress from the process tree, not the last log line. If one hangs, tell the user before stopping it.
