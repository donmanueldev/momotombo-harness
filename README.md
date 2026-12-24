# momotombo-harness

The agent harness Momotombo uses to build products with **Claude Code** and **Codex**:

- The agent does the work in your session and proves it works before saying so.
- It commits, pushes the branch, and opens the PR by itself once the work is verified. It asks before a merge, a push to `main`, a deploy, or anything that is hard to undo.
- Every correction you make becomes a rule, a check, or a doc the agents follow next time.

Its structure is inspired by [Codely's agent-harness](https://github.com/CodelyTV/agent-harness). See [Credits](#credits).

## Why

Most AI slop has six causes. The harness answers each one:

| Cause | Answer |
|-------|--------|
| The agent guesses your conventions | `docs/` per project with good and bad examples. `AGENTS.md` maps them so agents read only what the task needs |
| Big changes nobody can review | For a large feature, the agent posts the data shape, contracts, and phases before building, and stops only for what crosses the approval boundary |
| The same mistake comes back | A correction becomes a lint rule, test, or script; otherwise a versioned rule (Laravel Boost `record-rule`, or a doc with `create-rule` outside Laravel) |
| "Done" without proof | Agents verify what they changed and report exactly what ran |
| Generic, flat screens | A new screen or redesign is shown as an artifact and coded only after your OK, with one design skill per surface. For a big feature or when you ask for `momotombo-mode`: real references first, a bar for depth and identity, and a fresh critic that sees only the screenshots (`playbooks/ui.md`) |
| Generic, unsafe code | Principles for code, tests, architecture, and security, stack conventions, and reviews when you integrate |

## Two layers

```
GLOBAL (your machine)                      PROJECT (each product repo)
harness install                            harness init
───────────────────────────────            ─────────────────────────────────────
~/.claude + ~/.codex + ~/.agents           AGENTS.md (= CLAUDE.md): commands + docs map
  · global instructions (one file)         docs/: conventions that grow with every correction
  · momotombo-mode: playbooks + principles create-rule skill, pinned in skills-lock.json
  · 6 subagents, routed by model           .claude/: attribution + the rules a cloud session needs
  · git-conventions, /commit, /open-pr
  · Codex command rules, status line, settings (no hooks)
```

## Setup

Requirements: macOS, `git`, `jq` (the status line uses it), Go 1.23+ (`brew install go`), Node 22+ (for `npx`), and Claude Code and/or Codex. Without Codex, `install` and `doctor` skip its links.

```bash
git clone git@github.com:donmanueldev/momotombo-harness.git ~/momotombo-harness
~/momotombo-harness/bin/harness install --dry-run   # preview
~/momotombo-harness/bin/harness install             # apply; then `harness` is on your PATH
harness doctor
```

The CLI is one Go binary with no dependencies outside the standard library. `bin/harness` builds it on your machine into `.build/` the first time, and again when its source changes, such as after a `git pull`. No binary is published. Without Go it says what to install.

`install` never deletes your data:
- A file that differs from the harness is kept, unless you pass `--force`. With `--force` it is backed up first.
- Settings are **merged**: other tools' hooks and your keys stay, permissions are combined, and the keys the harness sets (`statusLine`, `attribution`) take the harness's value. `skillOverrides` turns off `impeccable` and `mobile-app-design`, which overlap the two design skills above; they stay on disk, and removing a line from `global/claude/settings.json` and from `~/.claude/settings.json` turns one back on. The previous file is backed up first.
- `harness undo` restores the last backup. Backups live in `~/.local/state/momotombo-harness/backups` (override with `HARNESS_BACKUP_DIR`), outside the checkout, because they hold copies of your own config.

### Update an existing install

```bash
git -C ~/momotombo-harness pull
harness install    # needed: it also takes the retired hooks out of your settings
harness doctor
```

## Start a product

```bash
cd ~/momotombo/my-product
harness init                     # detects Laravel, PHP, React, Expo, Go, Rust, Android, iOS, or pass --stack laravel,react
```

`init` also adds the skills only that stack needs (`project/skill-packs.txt`): Appllama's and the Expo and Software Mansion plugins on Expo, `write-swift` on iOS. Commit them. Claude plugins are downloaded per clone, so each teammate runs `harness init` once.

Then fill in the Architecture section of `AGENTS.md`, trim the seeded `docs/`, ask the agent to set up the kitchen (lint, static analysis, and the check commands for your stack, from `skills/momotombo-mode/kitchens/`), and commit.

With Laravel Boost (`boost.json`), Boost owns `AGENTS.md` and it is often gitignored. `init` then writes two guidelines: the docs map (`.ai/guidelines/docs-map.md`) and `.ai/guidelines/dependencies.md`, which lets agents install packages that meet the install criteria despite Boost's generic "no new dependencies without approval" line. Both are versioned, and Boost adds them to `AGENTS.md`. Run `php artisan boost:update` afterwards, and add new docs to that file by hand.

## Work in the cloud

A Claude Code cloud session clones the repository from GitHub and sees only what is in it, not your `~/.claude`. `harness init` adds what it needs, and never replaces what you have:

- `.claude/settings.json` with `attribution` (no co-author line, no PR footer, no session link). An existing file keeps its values and gets only the missing ones.
- `.claude/rules/cloud.md`: the few global rules that matter there (language, commit format, delivery, what to ask first, secrets, design first, the closing message). It is not a copy of the global instructions.

Repositories in `~/BN` get neither, and they are never proposed for the cloud.

Permission rules stay on your machine: in the cloud, "ask before a merge" is only an instruction. Protect `main` on GitHub (Settings, Branches: require a pull request and the CI check) so it holds there too.

```bash
harness cloud check                # this project
harness cloud check ~/momotombo    # a table with every project in the folder
```

| Result | When |
|---|---|
| **Nube** | Laravel, React, TypeScript, Go, and similar |
| **Mixto** | Expo, React Native, Android, or a cloud stack with an iOS part or local signing keys: logic, tests, and API in the cloud, the simulator on the Mac |
| **Solo Mac** | Only Xcode or Swift, a connected device, or local signing keys, and everything in `~/BN` |

It reads file names and package manifests, changes nothing, and never opens a key or a `.env` file. For Nube and Mixto it lists what is missing: a GitHub remote, a branch or commits not pushed, changes not committed, the two files above, and a versioned `AGENTS.md`.

**When the Mac is saturated**, the agent says so once per session, before a heavy step: what is loading it, and either the `claude --cloud "..."` command, the part that can move, or the processes worth closing (`playbooks/heavy-work.md`). It closes nothing of yours without asking.

**Commit author.** A cloud session commits as Claude unless the environment says otherwise. Set these four variables once in the cloud environment (environment menu, Edit, environment variables), never in the repository; new sessions pick them up:

```
GIT_AUTHOR_NAME=<your name>
GIT_AUTHOR_EMAIL=<your email>
GIT_COMMITTER_NAME=<your name>
GIT_COMMITTER_EMAIL=<your email>
```

The agent checks `git var GIT_AUTHOR_IDENT` and tells you before the first commit if it still says Claude; `harness doctor` warns about it too.

## Daily workflow

Talk to the agent in Spanish. It writes code and docs in English.

By default the agent works directly: it makes the change, runs the checks related to it, and shows the evidence.

- **Bugs, small features, text, small changes to a screen**: ask for it. No playbook and nothing to approve.
- **A new screen or a redesign**: you see the design in an artifact first, and the code starts after your OK.
- **Big features, migrations, autonomous work**: these use the `momotombo-mode` skill, and so does anything when you call it (`/momotombo-mode <task>`). The agent posts the data shape, contracts, and phases in a few lines and builds each phase on its own stacked branch.
- **Run until done**: `/goal <condition>` as a message of its own, with a command that proves the goal and a limit ("... or stop after 20 turns").
- **Commit, push, and PR**: the agent does them once the work is verified: the full check runs once, `reviewer` reads the diff once when it is large (again only if something was blocking), and a feature gets the `production-ready` pass. You merge. `/commit` and `/open-pr` are shortcuts for work that is already done.
- **Repositories held back**: `global/AGENTS.md` names the ones where the agent never commits, pushes, or opens a PR unless you ask. Today it is `~/BN`. `harness hold` lists every repository there and changes nothing; `harness hold --apply` adds permission `ask` rules to each one's `.claude/settings.local.json`, which stays out of git, and `--remove` takes them out. Run it before relying on the new flow; `doctor` fails while one is missing. These rules are Claude's: in Codex only the instructions hold it back.
- **The answer** starts with "Terminado" or "Falta X", then what happened and what you have to do, in plain words. Technical details go last.
- **Processes**: the agent reuses open simulators and closes only what it started.
- **When you correct the agent**, it tries to turn the correction into a lint rule, test, or script first, then a doc. `/create-rule` does both.

### Checks

The project's two commands: `check:fast` covers only what changed (each stack's own option: `--dirty`, `--changed`, `--onlyChanged`, a cache), and `check` runs everything, once, before the PR.

## Subagents

One table for both tools (`harness validate` checks it):

| Agent | Claude | Codex | Handles |
|-------|--------|-------|---------|
| `git-ops` | haiku | gpt-6-luna, low | the `/commit` and `/open-pr` shortcuts |
| `analyst` | sonnet | session model, medium | read-only exploration and root-cause analysis |
| `reviewer` | sonnet | session model, medium | failures in behavior, security, or requirements, before a PR (read-only) |
| `security-reviewer` | opus | session model, high | authz, injection, secrets, payments, uploads |
| `design-critic` | opus | session model, high | critique of new or redesigned screens, from screenshots |
| `worker` | opus | session model, high | independent code tasks run in parallel |

Both tools pick agents from their descriptions, and the playbooks name the ones they need.

## Safety

The harness installs no hooks. The ones it had (command guard, secret-read guard, format on edit, comment guard, stall watcher, loop, quality gate) blocked harmless commands and sent finished work back, so `install` takes them out of an existing setup and `doctor` flags any that is left. Hooks from other tools stay. What protects the machine now:

- **Claude permission rules** (`global/claude/settings.json`): let commits, pushes of a work branch, and `gh pr create` go without a prompt; ask before a merge (`gh pr merge`, or through `gh api`) and a push to `main`, `master`, or `develop`; and deny force-push, `reset --hard`, and the Read tool on `.env` files (`.env`, `.env.local`, `.env.production`, `.env.staging`, …), `~/.ssh`, AWS credentials, and key files anywhere on the disk (`.p8`, `.p12`, `.pfx`, `.pem`, `.key`, `.jks`, `.keystore`). The `.env` rules cover the folder the session works in.
- **Codex `.rules`** forbid force-push, pushes to `main`, `reset --hard`, `git clean` on the whole tree, forced checkouts, and `--no-verify`, and ask before `gh pr merge`, a `gh api` PUT, and a push to `develop`.
- **Instructions** cover the rest: a permission rule matches the text of a command, so it is a safety net, not a sandbox.

If a legitimate command is denied, run it yourself (prefix it with `!` in Claude Code).

## Commands

```
harness install [--dry-run] [--force]   link and merge the global layer
harness status                          what is installed, missing, or broken
harness doctor                          tools, links, and settings
harness undo [--dry-run] [--yes]        restore what the last install replaced
harness hold [--apply|--remove]         the repositories in ~/BN, where the agent must ask before a commit, push, or PR
harness init [dir] [--stack laravel,php,react,expo,go,rust,android,ios] [--no-codely] [--dry-run]
harness cloud check [dir]               Nube, Mixto, or Solo Mac, why, and what is missing (a folder of projects: a table)
harness check [--fast] [--list]         ShellCheck, validate, gofmt, go vet, go test, and Bats: what CI runs (--fast: suites for changed files)
harness validate                        skills, agents, settings, and script syntax
harness codex-agents                    regenerate Codex agents from the Claude ones
```

## Repository layout

```
global/AGENTS.md         → ~/.claude/CLAUDE.md and ~/.codex/AGENTS.md
global/claude/           Claude agents, status line, settings (merged)
global/codex/            Codex agents (generated) and .rules
global/skill-packs.txt   skills from other authors for any project (Matt Pocock, Emil Kowalski, taste-skill, unslop, agent-browser), installed by `harness install`
skills/                  → ~/.claude/skills and ~/.agents/skills
project/                 what `harness init` copies (docs/ seeds, stacks/ lint configs, claude/ for cloud sessions) and the skills it adds per stack (skill-packs.txt)
bin/harness              the command: builds the Go CLI when its source changed, then runs it
cmd/harness, internal/   the CLI (Go, standard library only) and its unit tests
tests/                   Bats suites, the contract of the CLI; CI runs them on macOS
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
- [Codely's agent-harness](https://github.com/CodelyTV/agent-harness) inspired this project. `harness init` installs their `create-rule` skill by reference.
