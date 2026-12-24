# momotombo-harness

The Momotombo agent harness for Claude Code and Codex. It has two layers:

- **Global** (`global/`, `skills/`): installed on a developer machine by `bin/harness install`. It links into `~/.claude`, `~/.codex`, and `~/.agents`.
- **Project** (`project/`): copied into a product repository by `bin/harness init`.

## Layout

- `global/AGENTS.md` → `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md`: one set of global instructions for both tools.
- `global/claude/`: Claude subagents (`agents/*.md`), optional rules (`rules/*.md`, none today), the status line, and the settings merged into `~/.claude/settings.json`.
- `global/codex/`: Codex custom agents (`agents/*.toml`), the `.rules` command policy, and the hooks merged into `~/.codex/hooks.json`.
- `global/hooks/guard-bash.sh`: the PreToolUse guard shared by Claude and Codex. It holds only the rules with no exceptions; anything else is an instruction or goes away.
- `global/hooks/quality-gate.sh`: runs the project's fast check when an agent stops, only in strict mode (`harness mode strict`; light is the default).
- `skills/<name>/` → `~/.claude/skills/` and `~/.agents/skills/` (Codex): skills shared by both tools.
- `bin/harness`: the CLI (`install`, `init`, `status`, `doctor`, `undo`, `check`, `validate`, `codex-agents`, `mode`, `loop`).
- `tests/`: Bats suites. CI runs `bin/harness check` (ShellCheck, `validate`, Bats) on macOS. `tests/evals/` holds the before/after evals, run by hand (they cost tokens).
- `global/skill-packs.txt`: skills from other authors that `harness install` adds by reference with a pinned skills CLI, for both tools (the CLI is pinned; skill content follows each repo's default branch). Add a skill there instead of copying it into `skills/`. A skill for one stack goes in `project/skill-packs.txt`, which `harness init` installs only in the projects that need it. When you drop or move a global skill, add it to `RETIRED_SKILLS` in `bin/harness` so `install` removes it from existing machines.

## Commands

**Check:** `bin/harness check` runs ShellCheck, `validate`, and every Bats suite: what CI runs. Run it before committing.

**Fast check:** `bin/harness check --fast` runs ShellCheck, `validate`, and only the Bats suites that cover the changed files. Run it while working; in strict mode the quality gate runs it when an agent stops.

```bash
bin/harness install --dry-run   # preview, then: bin/harness install
bin/harness doctor              # tools, links, hooks
bin/harness check --fast --list # which suites the fast check would run
```

## Rules for changes here

- Scope: a feature belongs here only if it changes how agents work in any Momotombo project (instructions, roles, guardrails, project setup). Tooling for one machine or one incident (memory monitors, process cleanup, OS maintenance) stays out.
- Run `bin/harness check` before committing. When you add a hook, a test file, or a CLI command, map it in `check_suites` in `bin/harness` so the fast check runs its suite.
- Bats runs on macOS bash 3.2, where a failing `[[ ]]` mid-test does NOT fail the test. End every `[[ ]]` assertion with `|| return 1`.
- Every subagent exists for both tools: `global/claude/agents/<name>.md` and `global/codex/agents/<name>.toml`, with the same name and role. The `.md` is the source: edit it, then run `bin/harness codex-agents` to regenerate the `.toml`, which also inlines the skills the agent preloads (`skills:`), so regenerate after editing one of those skills too (`validate` fails on drift). The routing tables in `global/AGENTS.md` and `README.md` must match each agent's `model:` (`validate` checks them).
- Commit and PR formats live only in `skills/git-conventions/` (pull requests in `references/pull-requests.md`). The `git-ops` agent and the `commit` and `open-pr` skills point to it; don't copy the rules elsewhere.
- Changes to `global/hooks/guard-bash.sh` need a blocked case and an allowed case in `tests/hooks.bats`.
- The harness's own scripts use no compiled tools and no other interpreters: bash plus `jq`, so installing it needs nothing else (`npx` only fetches the skill packs and the Codely skill, and is skipped when missing).
- Don't add skills that already ship through plugins, Laravel Boost, or the Codely skills.
- Everything in the repo is in English, except the Spanish PR-body template in `skills/git-conventions` (PR descriptions are in Spanish).
