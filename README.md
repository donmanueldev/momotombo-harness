# momotombo-harness

The agent harness Momotombo uses to build products with **Claude Code** and **Codex**:

- The agent does the work in your session and proves it works before saying so.
- It asks only before what leaves your machine or is hard to undo.
- Every correction you make becomes a rule, a check, or a doc the agents follow next time.

Its structure is inspired by [Codely's agent-harness](https://github.com/CodelyTV/agent-harness). See [Credits](#credits).

## Why

Most AI slop has six causes. The harness answers each one:

| Cause | Answer |
|-------|--------|
| The agent guesses your conventions | `docs/` per project with good and bad examples. `AGENTS.md` maps them so agents read only what the task needs |
| Big changes nobody can review | For a large feature, the agent posts the data shape, contracts, and phases before building, and stops only for what crosses the approval boundary |
| The same mistake comes back | A correction becomes a lint rule, test, or script; otherwise a versioned rule (Laravel Boost `record-rule`, or `codely-doc-create` outside Laravel) |
| "Done" without proof | Agents verify what they changed and report exactly what ran |
| Generic, flat screens | One design skill per surface and a look at the screenshot. For a big feature or when you ask for `momotombo-mode`: real references first, a bar for depth and identity, and a fresh critic that sees only the screenshots (`playbooks/ui.md`) |
| Generic, unsafe code | Principles for code, tests, architecture, and security, stack conventions, and reviews when you integrate |

## Two layers

```
GLOBAL (your machine)                      PROJECT (each product repo)
harness install                            harness init
───────────────────────────────            ─────────────────────────────────────
~/.claude + ~/.codex + ~/.agents           AGENTS.md (= CLAUDE.md): commands + docs map
  · global instructions (one file)         docs/: conventions that grow with every correction
  · momotombo-mode: playbooks + principles codely-doc-create, pinned in skills-lock.json
  · 6 subagents, routed by model
  · git-conventions, /commit, /open-pr
  · guard hook, format-on-edit, quality gate (strict mode only), loop hook, stall watcher, Codex rules
  · status line, settings
```

## Setup

Requirements: macOS, `git`, `jq`, Node 22+ (for `npx`), and Claude Code and/or Codex. Without Codex, `install` and `doctor` skip its links and hook.

```bash
git clone git@github.com:donmanueldev/momotombo-harness.git ~/momotombo-harness
~/momotombo-harness/bin/harness install --dry-run   # preview
~/momotombo-harness/bin/harness install             # apply; then `harness` is on your PATH
harness doctor
```

`install` never deletes your data:
- A file that differs from the harness is kept, unless you pass `--force`. With `--force` it is backed up first.
- Settings are **merged**: other tools' hooks and your keys stay, permissions are combined, and the keys the harness sets (`model`, `statusLine`, `attribution`, its own hooks) take the harness's value. The previous file is backed up first.
- `harness undo` restores the last backup. Backups live in `~/.local/state/momotombo-harness/backups` (override with `HARNESS_BACKUP_DIR`), outside the checkout, because they hold copies of your own config.

In Codex, approve the guard hook once with `/hooks`.

### Update an existing install

```bash
git -C ~/momotombo-harness pull
harness install    # needed: it also removes the hooks that were retired from your settings
harness doctor
```

`install` also removes, with a backup, the global skills and plugins that the harness no longer installs for every project: `emil-design-eng` and `apple-design` (`animate` covers their motion work), and the Expo, Swift, and Kotlin ones, which are now [installed per project](#skills-from-other-authors). It only removes a skill that the skills CLI recorded from the harness's source, so your own copies stay. Run `harness init` once in each existing Expo, iOS, or Android project to get its skills back there, and commit the result.

`install` never turns strict mode on. In each product repo, ask the agent to update `check:fast` from its kitchen: the old one ran the whole suite.

## Start a product

```bash
cd ~/momotombo/my-product
harness init                     # detects Laravel, PHP, React, Expo, Go, Rust, Android, iOS, or pass --stack laravel,react
```

Then fill in the Architecture section of `AGENTS.md`, trim the seeded `docs/`, ask the agent to set up the kitchen (lint, static analysis, and the check commands for your stack, from `skills/momotombo-mode/kitchens/`), and commit.

With Laravel Boost (`boost.json`), Boost owns `AGENTS.md` and it is often gitignored. `init` then writes two guidelines: the docs map (`.ai/guidelines/docs-map.md`) and `.ai/guidelines/dependencies.md`, which lets agents install packages that meet the install criteria despite Boost's generic "no new dependencies without approval" line. Both are versioned, and Boost adds them to `AGENTS.md`. Run `php artisan boost:update` afterwards, and add new docs to that file by hand.

## Skills from other authors

They are installed by reference with a pinned skills CLI, for Claude Code and Codex, and never copied into this repository.

- **On every machine** (`global/skill-packs.txt`, by `harness install`): what any project can use.
- **Only in the projects that need them** (`project/skill-packs.txt`, by `harness init`), so a Laravel session doesn't load mobile skills:

| Project | Skills | Claude plugins |
|---|---|---|
| Expo | `appllama-app-design-skill`, `appllama-usage` | `expo`, `skills@swmansion` |
| Native iOS, or Swift in an Expo module (`modules/`) | `write-swift` | |
| Java in an Android app or an Expo module | `kotlin-tooling-java-to-kotlin` | |

The skills go in `.agents/skills` and `.claude/skills`, with their sources in `skills-lock.json`. The plugins are turned on in the project's `.claude/settings.json`; a plugin the project set to `false` stays off. Commit these files. When a teammate clones the project, `harness init` installs the plugins their machine lacks. Re-run it too when the project gains its first Swift or Java module.

## Daily workflow

Talk to the agent in Spanish. It writes code and docs in English.

By default the agent works directly: it makes the change, runs the checks related to it, and shows the evidence.

- **Bugs, small features, screens, text**: ask for it. No playbook, no review agents, nothing to approve.
- **Big features, migrations, autonomous work**: these use the `momotombo-mode` skill, and so does anything when you call it (`/momotombo-mode <task>`). The agent posts the data shape, contracts, and phases in a few lines and builds each phase on its own stacked branch.
- **Run until done**: `/goal <condition>` as a message of its own, with a command that proves the goal and a limit ("... or stop after 20 turns"). `harness loop` is the fallback where `/goal` doesn't exist.
- **Commit**: ask, or `/commit`.
- **PR or merge**: the full check runs once, `reviewer` reads the diff once (again only if something was blocking), and a feature gets the `production-ready` pass. `/open-pr` runs only the full check and opens the PR. You merge.
- **When you correct the agent**, it tries to turn the correction into a lint rule, test, or script first, then a doc with `/codely-doc-create`.

### Light and strict

```bash
harness mode status    # light, unless you changed it
harness mode strict    # the quality gate runs the fast check each time an agent stops
harness mode light
```

| | light (default) | strict |
|---|---|---|
| When the agent stops | nothing runs, nothing blocks | the project's fast check runs; a failure sends the agent back, at most 2 rounds |
| Guard hook, secrets, `main` | protected | protected |

The mode is saved for the machine, in both tools. Turned on in the middle of a session, strict has no starting point for it, so it judges everything uncommitted; the next session judges only its own changes. `MOMOTOMBO_GATE` wins over it for one session: `MOMOTOMBO_GATE=on claude` turns the gate on and `MOMOTOMBO_GATE=off claude` turns it off.

The project's two commands: `check:fast` covers only what changed (each stack's own option: `--dirty`, `--changed`, `--onlyChanged`, a cache), and `check` runs everything, once, before the PR.

## Subagents

One table drives both tools (`global/AGENTS.md`):

| Agent | Claude | Codex | Handles |
|-------|--------|-------|---------|
| `git-ops` | haiku | gpt-6-luna, low | the `/commit` and `/open-pr` shortcuts |
| `analyst` | sonnet | session model, medium | read-only exploration and root-cause analysis |
| `reviewer` | sonnet | session model, medium | failures in behavior, security, or requirements, before a PR (read-only) |
| `security-reviewer` | opus | session model, high | authz, injection, secrets, payments, uploads |
| `design-critic` | opus | session model, high | critique of new or redesigned screens, from screenshots |
| `worker` | opus | session model, high | independent code tasks run in parallel |

Claude picks agents from their descriptions. Codex spawns them when the instructions say so.

## Safety

- **Guard hook** (`global/hooks/guard-bash.sh`): runs in Claude and Codex, including inside subagents. It blocks:
  - force-push, `--mirror`/`--all` pushes, `--no-verify` and `commit -n`, `core.hooksPath` overrides, `reset --hard`, `checkout .` / `restore .`, and `git clean -f` on the whole tree (`git clean -fd <path>` inside the repository is allowed)
  - pushes to `main`/`master`/`develop`, and commits, merges, cherry-picks, and reverts on `main`/`master`, even after `cd` or with `git -C` (`pull` and `merge --ff-only` stay allowed, and so do local commits and merges on `develop`)
  - `rm -r` on `/`, `~`, `.`, or `*`
  - printing, sourcing, or copying `.env` / `.env.*` files (`cat`, `grep`, `source`, `cp`, `git show`, …); templates like `.env.example` or `.env.local.example` stay readable. This check is best effort (an interpreter such as `node -e`, `find -exec`, or a path built at runtime can still read the file); the Read deny rules below are the real control
- **Codex `.rules`** forbid the same git operations, as a second line of defense.
- **Claude deny rules** block the Read tool on `.env` files (`.env`, `.env.local`, `.env.production`, `.env.staging`, …), `~/.ssh`, and AWS credentials.
- **Stall watcher** (`global/hooks/stall-watch.sh`, Claude only): a `PostToolUse` hook with `asyncRewake` that watches each command Claude runs with `run_in_background`. When the command has written no output for 10 minutes and its processes use under 5% CPU in total, it wakes Claude with a diagnosis (processes, the newest log and its last lines) and posts a macOS notification. It never stops anything. It reports once per command, and it doesn't report while the command listens on a port (a dev server). It only catches low-CPU stalls: a busy sibling process can hide a hung one. Tune it with `HARNESS_STALL_SECONDS`, `HARNESS_STALL_CPU`, and `HARNESS_STALL_POLL`. Codex has no equivalent hook, so its agents set their own check. It needs `lsof`, which macOS ships.
- **Format on edit** (`global/hooks/format-on-edit.sh`, Claude and Codex): a `PostToolUse` hook on file edits that formats each edited file with the formatter the project or machine already has (Pint or PHP CS Fixer, Biome or Prettier, gofumpt or gofmt, rustfmt, ktlint, google-java-format, swift-format or SwiftFormat, clang-format). It never installs anything, never blocks, and prints nothing. It only formats: lint fixes like removing unused imports would undo work in progress, so lint runs in the project's checks.
- **Quality gate** (`global/hooks/quality-gate.sh`, Claude and Codex): a `SessionStart` and `Stop` hook that only works in strict mode. It records a snapshot of the working tree when the session starts, so it judges only what the session changed. When the agent stops with source changes, it runs the project's fast check (`**Fast check:**` in `AGENTS.md`, or a `check:fast` script). A failure sends the agent back, at most 2 times in a row; then the stop goes through and you see a message. A diff that already passed or a running `harness loop` costs nothing.
- **Loop hook** (`global/hooks/loop-stop.sh`, Claude and Codex): a `Stop` hook for autonomous runs without `/goal`. `harness loop start --max N --done "<command>" "<goal>"` records a loop for the current repository (state in `~/.local/state/momotombo-harness/loops`, outside the repo). Each time the agent tries to stop, the hook runs the done command: if it passes, after N rounds, or when it fails with the same output 3 rounds in a row, the loop ends; otherwise the agent gets the goal, the minutes since the loop started, and the failing output back and keeps working. `harness loop stop` ends it early. Without a loop it does nothing.

If a legitimate command is blocked, run it yourself (prefix it with `!` in Claude Code).

## Commands

```
harness install [--dry-run] [--force]   link and merge the global layer
harness status                          what is installed, missing, or broken
harness doctor                          tools, links, and hooks
harness undo [--dry-run] [--yes]        restore what the last install replaced
harness init [dir] [--stack laravel,php,react,expo,go,rust,android,ios] [--no-codely] [--dry-run]
harness check [--fast] [--list]         ShellCheck, validate, and Bats: what CI runs (--fast: suites for changed files)
harness mode [light|strict|status]      run the quality gate when an agent stops (strict) or not (light, the default)
harness validate                        skills, agents, settings, and script syntax
harness loop start --max N --done "<command>" "<goal>"   keep the agent working until the command passes
harness loop status | stop               show or end the loop of this repository (stale after 12 hours without a round)
harness codex-agents                    regenerate Codex agents from the Claude ones
```

## Repository layout

```
global/AGENTS.md         → ~/.claude/CLAUDE.md and ~/.codex/AGENTS.md
global/claude/           Claude agents, status line, settings (merged)
global/codex/            Codex agents (generated), .rules, hooks (merged)
global/hooks/            guard-bash.sh, format-on-edit.sh, quality-gate.sh, loop-stop.sh (both tools), stall-watch.sh (Claude)
global/skill-packs.txt   skills from other authors (Matt Pocock, Emil Kowalski, taste-skill, unslop, agent-browser), installed by `harness install`
skills/                  → ~/.claude/skills and ~/.agents/skills
project/                 what `harness init` adds: docs/ seeds, stacks/ lint configs, skill-packs.txt (skills per stack), claude/ (Expo plugins)
bin/harness              the CLI (bash + jq)
tests/                   Bats suites; CI runs them on macOS
tests/evals/             before/after evals of the harness on a real product repo (by hand; costs tokens)
```

## Evals

To check that a harness change makes agents better, not just different, run the same tasks on the same product commit before and after the change, and compare the scores:

```bash
tests/evals/run.sh ~/code/some-product before
# change the harness, then harness install
tests/evals/run.sh ~/code/some-product after
```

Each task in `tests/evals/tasks/` runs headless in its own throwaway worktree. A fresh worktree has no `vendor/`, `node_modules/`, or `.env`: set `EVAL_SETUP` to the commands that install them, or the check fails for reasons that have nothing to do with the agent. `score.sh` prints one JSON line per task: comments added, hand-written regex, packages added, source and test files changed, lines added, and whether the project's `**Check:**` passes. Results land in `tests/evals/results/` (git-ignored).

## Credits

- [Laravel Boost](https://laravel.com/docs/boost) owns Laravel conventions, skills, docs search, and project rules in Laravel projects; the harness adds only what Boost doesn't cover.
- [pstack](https://github.com/cursor/plugins/tree/main/pstack) by poteto (MIT): `momotombo-mode` and its principles are adapted from it.
- [agent-skills](https://github.com/addyosmani/agent-skills) by Addy Osmani (MIT): the never-lower-the-bar rule, the logging lens in `production-ready`, and the expand/contract migration rule are adapted from it.
- Full license notices for both are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- [Codely's agent-harness](https://github.com/CodelyTV/agent-harness) inspired this project. `harness init` installs their `codely-doc-create` skill by reference.
