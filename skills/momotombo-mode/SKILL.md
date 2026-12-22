---
name: momotombo-mode
description: How to do any engineering task in a Momotombo project, in any stack. Use for every task that investigates, changes, fixes, refactors, speeds up, or integrates code. Picks a playbook and applies the code, test, architecture, and security principles.
license: MIT
metadata:
  author: momotombodevs
  version: "2.0.0"
  adapted-from: https://github.com/cursor/plugins/tree/main/pstack (MIT), https://github.com/addyosmani/agent-skills (MIT)
---

# Momotombo mode

Ship less code of higher quality, and prove it works. The playbook, principle, and kitchen files live next to this file: `playbooks/<name>.md`, `principles/<name>.md`, and `kitchens/<stack>.md` (`kitchens/laravel.md`, `kitchens/php.md`, `kitchens/react.md`, `kitchens/expo.md`, `kitchens/go.md`, `kitchens/rust.md`, `kitchens/android.md`, `kitchens/ios.md`: the lint, analysis, and check setup per stack). Read only the kitchen and docs for the stack of the files you touch; never load the others. A kitchen's `Setup` section is for `playbooks/setup-kitchen.md`; while coding in a configured project, read only its other sections.

## Start

1. Say the goal and the smallest change that meets it in one line, then proceed.
2. Follow the project's `AGENTS.md` (already loaded), read the rules in `.ai/rules/index.md` (Laravel Boost) that match the files you'll touch, and only the `docs/` its map lists for this task. Use the stack's official skills and, in Laravel, Boost's `search-docs`. The code, the docs, and live sources are the truth; memory is not.
3. Pick the playbook and follow it.

## Playbooks

| Playbook | When |
|---|---|
| `playbooks/investigate.md` | A question: how does X work, why is Y like this. No edits. |
| (no playbook) | A trivial change: copy, a config value, a one-line fix. Change it, add or adjust the test if behavior changed, run the fast check, reply. No docs or production-ready. |
| `playbooks/bug-fix.md` | Something is broken. |
| `playbooks/feature.md` | New or changed behavior that fits in existing modules. Built test-first. |
| `playbooks/ui.md` | A screen or component is created or changes, or the user says the UI looks bad, generic, or flat (its "Size it" step keeps a small tweak small). |
| `playbooks/big-feature.md` | Three or more vertical slices, a new data model, a migration on shared data, or a plan with several phases. Delivers one branch, and PR when asked, per phase. |
| `playbooks/refactor.md` | Change structure without changing behavior. |
| `playbooks/perf.md` | Something measured is slow. |
| `playbooks/production-ready.md` | The team lead's pass at the end of a feature or big feature, and before integrating: users and roles, security, database, backend, frontend, devops. Only the lenses the change touched. |
| `playbooks/integrate.md` | The user asks to commit, open a PR, or merge. |
| `playbooks/setup-kitchen.md` | The project lacks a linter, type checker, test runner, or check command, or the user corrects the same mistake twice. |
| `playbooks/autonomous-run.md` | "Run until done", "I'm going to bed", `/goal`: a long task whose goal a command can check. |
| `playbooks/parallel.md` | Work that splits into independent tasks on disjoint files. Lead mode (opt-in, suggest and wait) for audits, bug hunts, release prep, large refactors. |

## Principles

Read a principle's file in full the first time it applies in a session. In your reply, name the principles that changed a decision.

**Core**
- `principles/smallest-change.md`: sizing any diff. The smallest change that solves the problem; no layers "for later".
- `principles/subtract-before-add.md`: before adding. First delete dead code, duplicates, and needless checks in the code you are about to change.
- `principles/fix-root-causes.md`: debugging. Fix where the system first went wrong, never around the symptom.
- `principles/minimize-reader-load.md`: shaping code. Fewer layers, less hidden state, one-caller wrappers inlined.
- `principles/code-says-what.md`: writing code. Names carry the what; a comment only for a non-obvious constraint or a why the code can't show.
- `principles/build-the-lever.md`: repetitive or provable work. Write the script, codemod, or check instead of hand edits.
- `principles/use-the-ecosystem.md`: before writing a helper, validator, regex, or UI primitive, and when adding a package. Built-in, installed, or well-known package first (`catalog.md`); generators before typing; install without asking when it meets the criteria.
- `principles/attack-the-premise.md`: two fixes on one premise failed. Test the premise before a third fix.

**Architecture**
- `principles/deep-modules.md`: where code goes and what it exposes. Small interfaces over deep behavior, dependencies pointing inward, an interface only at a real seam (external services).
- `principles/model-the-domain.md`: stateful or branchy logic. Encode the domain in one structure, not scattered conditionals.
- `principles/derive-dont-sync.md`: state that copies other state. Compute it; don't keep copies in sync with effects, watchers, or observers.
- `principles/boundary-discipline.md`: validation and errors. Guard at the edges, trust types inside, keep logic pure.
- `principles/type-discipline.md`: types and signatures. Make illegal states unrepresentable; parse external data once.
- `principles/idempotent-operations.md`: commands, jobs, webhooks, retries. Same end state however many times it runs.
- `principles/migrate-then-delete-legacy.md`: a new API, pattern, or schema with old callers. Move internal callers and delete the old path in one change; expand, migrate, contract for databases and APIs that shipped apps still call.
- `principles/make-it-observable.md`: behavior that runs in production. Structured logs, metrics, and reported errors that show it works.

**Tests and verification**
- `principles/test-behavior-not-implementation.md`: writing or keeping a test. Assert what users of the code observe.
- `principles/prove-it-works.md`: before saying done. Verify on the real artifact, not "it compiles".
- `principles/sequence-verifiable-units.md`: multi-step work. Small units, each ending in a passing check.
- `principles/never-lower-the-bar.md`: a check fails. Fix the code; never suppress, skip, stub, or loosen a threshold to get green.

**Security**
- `principles/authorize-at-the-boundary.md`: any input or protected action. Validate and authorize on the server, every time.
- `principles/least-privilege.md`: tokens, roles, queries, permissions. Grant only what the task needs.
- `principles/secrets-and-pii-never-logged.md`: logs, errors, prompts, analytics. No secrets or personal data, ever.
- `principles/safe-defaults.md`: new endpoints, flags, config. Deny by default; fail closed.

**Working style**
- `principles/guard-the-context-window.md`: bulk reading. Send it to `analyst`; keep summaries here.
- `principles/never-block-on-the-human.md`: tempted to ask. Proceed on reversible work; ask only at the approval boundary.
- `principles/encode-lessons-in-structure.md`: a correction or a repeated instruction. Turn it into a lint, test, type, or script.

## Autonomy

- Proceed without asking on anything local and reversible.
- Ask first only at the approval boundary in the global instructions: what leaves the machine or is hard to undo.
- "Don't stop", "run until done", a `/goal` written in the request, or "I'm going to bed" means `playbooks/autonomous-run.md`.
- Give your real judgment. Push back when a request or an approach doesn't earn its place.

## Subagents

- You write the code in this session. Subagents start cold and slow the user down. This is a deliberate tradeoff against pstack's lead-delegates model: for product work at Momotombo's size, one deep session is faster than briefing and reviewing a delegate. Delegate when the work earns it: bulk reading, or tasks on disjoint files that truly run in parallel. The one exception is lead mode in `playbooks/parallel.md`, and only when the user approves it.
- `analyst`: bulk reading or a wide search, so raw files stay out of this context.
- `worker`: only for independent tasks that touch disjoint files, run in parallel, each in its own worktree (`playbooks/parallel.md`). You review every diff it returns.
- `reviewer`, `comment-sicko`: only in `playbooks/integrate.md`.
- `security-reviewer`: in `playbooks/integrate.md`, and in `playbooks/production-ready.md` when auth, payments, personal data, uploads, or integrations changed. Once per change: integrate skips it if production-ready already ran it on the same diff.
- `design-critic`: only in `playbooks/ui.md`, on design work (a new screen, a redesign, a layout change), never on a tweak. It judges the screenshots, not the code.
- A subagent sees nothing of this conversation. Give it the goal, file paths, constraints, and what to return. Its findings are input, not orders: check each one and act on those that hold.

## Verification

- While working, run only the project's fast check (`check:fast`, from its `AGENTS.md` or kitchen) or the tests that cover what you changed. Never the full suite after every edit.
- Check behavior on the surface it lives on, only for what changed:
  - API or backend: call the endpoint or command and read the response and the stored data.
  - Web screen: drive it with `agent-browser` (Pest browser tests in Laravel for flows worth keeping as tests; Playwright only if the project already uses it) and take screenshots at phone and desktop widths.
  - Mobile screen (Expo, React Native, native Android or iOS): drive it with argent on a local simulator or emulator: `argent-metro-debugger` to start a React Native app, `argent-ui-testing` to drive and screenshot it, and `argent-create-e2e` to save the flow as an e2e test that runs again later. Never a billed cloud simulator (`simulator_start`) when a local one exists.
  - "Inconclusive" or the wrong surface is not a pass.
- Run the full check command only in `playbooks/integrate.md`, in the background.
- The hooks (comment guard, format on edit, quality gate) are described in the global instructions, under Safety. Don't run the formatter by hand, and treat a hook finding like a failing test.
## Reply

Lead with the result. Give each claim its evidence (command output, a screenshot, a value read) or label it inferred. Short sentences. No option menus for work the user already asked for, and never hand the user a check you could run.
