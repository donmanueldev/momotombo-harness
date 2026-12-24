# momotombo-harness

The Momotombo agent harness for Claude Code and Codex. It has two layers:

- **Global** (`global/`, `skills/`): installed on a developer machine by `bin/harness install`. It links into `~/.claude`, `~/.codex`, and `~/.agents`.
- **Project** (`project/`): copied into a product repository by `bin/harness init`. `project/claude/` is what a cloud session needs there, because it never sees `~/.claude`: keep it to the few rules that matter in the cloud. This repository carries its own copies in `.claude/` (`init` refuses to run here): after editing `project/claude/`, copy the file there.

## Layout

- `global/AGENTS.md` → `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md`: one set of global instructions for both tools.
- `global/claude/`: Claude subagents (`agents/*.md`), optional rules (`rules/*.md`, none today), the status line, and the settings merged into `~/.claude/settings.json`.
- `global/codex/`: Codex custom agents (`agents/*.toml`), and the `.rules` command policy.
- `skills/<name>/` → `~/.claude/skills/` and `~/.agents/skills/` (Codex): skills shared by both tools.
- `bin/harness`: a short launcher that builds the Go CLI into `.build/` when its source changed, then runs it. The CLI is `cmd/harness` (entry point), `internal/cli` (one file per command) and `internal/jsonx` (JSON that keeps the order of keys). Commands: `install`, `init`, `status`, `doctor`, `undo`, `hold`, `cloud check`, `check`, `validate`, `codex-agents`.
- `tests/`: Bats suites, the contract of the CLI. CI runs `bin/harness check` (ShellCheck, `validate`, gofmt, go vet, go test, Bats) on macOS. `tests/evals/` holds the before/after evals, run by hand (they cost tokens).
- `global/skill-packs.txt`: skills from other authors that `harness install` adds by reference with a pinned skills CLI, for both tools (the CLI is pinned; skill content follows each repo's default branch). Add a skill there instead of copying it into `skills/`. One that serves a single stack goes in `project/skill-packs.txt`, and `harness init` adds it to the project.

## Commands

**Check:** `bin/harness check` runs ShellCheck, `validate`, gofmt, `go vet`, `go test`, and every Bats suite: what CI runs. Run it before committing.

**Fast check:** `bin/harness check --fast` runs the same, with only the Bats suites that cover the changed files. Run it while working.

In a cloud session, install what the checks need first: `apt-get install -y bats shellcheck`.

```bash
bin/harness install --dry-run   # preview, then: bin/harness install
bin/harness doctor              # tools, links, settings
bin/harness check --fast --list # which suites the fast check would run
```

## Rules for changes here

- Scope: a feature belongs here only if it changes how agents work in any Momotombo project (instructions, roles, guardrails, project setup). Tooling for one machine or one incident (memory monitors, process cleanup, OS maintenance) stays out.
- Run `bin/harness check` before committing. When you add a test file or a CLI command, map it in `suitesFor` in `internal/cli/check.go` so the fast check runs its suite.
- Bats runs on macOS bash 3.2, where a failing `[[ ]]` mid-test does NOT fail the test. End every `[[ ]]` assertion with `|| return 1`.
- Every subagent exists for both tools: `global/claude/agents/<name>.md` and `global/codex/agents/<name>.toml`, with the same name and role. The `.md` is the source: edit it, then run `bin/harness codex-agents` to regenerate the `.toml`, which also inlines the skills the agent preloads (`skills:`), so regenerate after editing one of those skills too (`validate` fails on drift). The routing table in `README.md` must match each agent's `model:` (`validate` checks it).
- Commit and PR formats live only in `skills/git-conventions/` (pull requests in `references/pull-requests.md`). The `git-ops` agent and the `commit` and `open-pr` skills point to it; don't copy the rules elsewhere. The one exception is the short summary a cloud session needs, in `project/claude/rules/cloud.md`: update it when the format changes.
- No hooks: they were removed because they blocked harmless work. A rule is an instruction, a permission rule, or a project check. `retiredHooks` in `internal/cli/settings.go` lists the old ones so `install` takes them out of existing setups; keep it.
- The CLI is Go with the standard library only: justify any dependency in the PR. It is built on each machine and no binary is published. What a command prints or changes needs a Bats test; logic with many cases gets a Go test. bash stays for the launcher, the status line (with `jq`), and the evals (`npx` only fetches the skill packs and the Codely skill, and is skipped when missing).
- Don't add skills that already ship through plugins, Laravel Boost, or the Codely skills.
- Everything in the repo is in English, except the Spanish PR-body template in `skills/git-conventions` (PR descriptions are in Spanish).
