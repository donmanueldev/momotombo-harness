#!/usr/bin/env bats
# Tests for bin/harness global-layer commands, run against a fake HOME and a fake harness checkout.

setup() {
    PROJECT_DIR="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    TEST_TMP="$(cd "$(mktemp -d)" && pwd -P)"
    export HOME="$TEST_TMP/home"
    unset XDG_STATE_HOME HARNESS_BACKUP_DIR # keep backups inside the fake HOME
    export CODEX_HOME="$HOME/.codex"
    export HARNESS_LEGACY_DIRS="$TEST_TMP/old-checkout"
    REPO="$TEST_TMP/harness"
    mkdir -p "$HOME" "$CODEX_HOME" "$REPO/bin" "$REPO/skills/demo" "$REPO/global/claude/agents" "$REPO/global/codex/agents" \
             "$REPO/global/claude/rules" "$REPO/global/codex/rules" "$REPO/global/hooks"
    cp "$PROJECT_DIR/bin/harness" "$REPO/bin/harness"
    cp -R "$PROJECT_DIR/project" "$REPO/project"
    printf -- '---\nname: demo\ndescription: Demo skill\nlicense: MIT\nmetadata:\n  version: "1.0.0"\n---\nBody\n' > "$REPO/skills/demo/SKILL.md"
    printf -- '---\nname: git-ops\ndescription: Git\nmodel: haiku\n---\nBody\n' > "$REPO/global/claude/agents/git-ops.md"
    "$REPO/bin/harness" codex-agents >/dev/null
    printf '# global\n\n| Task | Agent | Claude | Codex |\n|---|---|---|---|\n| Commits | `git-ops` | haiku | gpt-6-luna, low |\n' > "$REPO/global/AGENTS.md"
    echo "# pr rules" > "$REPO/global/claude/rules/pr-titles.md"
    echo 'prefix_rule(pattern=["git", "push", "--force"], decision="forbidden")' > "$REPO/global/codex/rules/momotombo.rules"
    printf '#!/bin/bash\nexit 0\n' > "$REPO/global/hooks/guard-bash.sh"
    chmod +x "$REPO/global/hooks/guard-bash.sh"
    echo '{"model": "opus", "permissions": {"deny": ["Read(**/.env)"]}}' > "$REPO/global/claude/settings.json"
    echo '{"hooks": {"PreToolUse": [{"matcher": "^Bash$", "hooks": [{"type": "command", "command": "guard-bash.sh"}]}]}}' > "$REPO/global/codex/hooks.json"
}

teardown() {
    rm -rf "$TEST_TMP"
}

harness() {
    "$REPO/bin/harness" "$@"
}

snapshot() {
    find "$1" | LC_ALL=C sort | while IFS= read -r path; do
        if [ -L "$path" ]; then echo "$path -> $(readlink "$path")"
        elif [ -f "$path" ]; then echo "$path $(cksum < "$path")"
        else echo "$path"
        fi
    done
}

@test "install links skills for both agents, instructions, agents, rules, and hooks" {
    run harness install
    [[ "$status" -eq 0 ]] || return 1
    [[ "$(readlink "$HOME/.claude/skills/demo")" == "$REPO/skills/demo" ]] || return 1
    [[ "$(readlink "$HOME/.agents/skills/demo")" == "$REPO/skills/demo" ]] || return 1
    [[ "$(readlink "$HOME/.claude/CLAUDE.md")" == "$REPO/global/AGENTS.md" ]] || return 1
    [[ "$(readlink "$HOME/.codex/AGENTS.md")" == "$REPO/global/AGENTS.md" ]] || return 1
    [[ "$(readlink "$HOME/.claude/agents/git-ops.md")" == "$REPO/global/claude/agents/git-ops.md" ]] || return 1
    [[ "$(readlink "$HOME/.codex/agents/git-ops.toml")" == "$REPO/global/codex/agents/git-ops.toml" ]] || return 1
    [[ "$(readlink "$HOME/.claude/rules/pr-titles.md")" == "$REPO/global/claude/rules/pr-titles.md" ]] || return 1
    [[ "$(readlink "$HOME/.codex/rules/momotombo.rules")" == "$REPO/global/codex/rules/momotombo.rules" ]] || return 1
    [[ "$(readlink "$HOME/.claude/hooks/guard-bash.sh")" == "$REPO/global/hooks/guard-bash.sh" ]] || return 1
    [[ "$(readlink "$HOME/.codex/hooks/guard-bash.sh")" == "$REPO/global/hooks/guard-bash.sh" ]] || return 1
    [[ "$(readlink "$HOME/.local/bin/harness")" == "$REPO/bin/harness" ]] || return 1
}

@test "install is idempotent and quiet the second time" {
    mkdir -p "$HOME/.claude"
    echo '{"theme": "dark"}' > "$HOME/.claude/settings.json"
    harness install
    before=$(snapshot "$HOME")
    run harness install
    [[ "$status" -eq 0 ]] || return 1
    [[ "$output" != *"✓ ~/"* ]] || return 1
    [[ "$(snapshot "$HOME")" == "$before" ]] || { diff <(echo "$before") <(snapshot "$HOME"); return 1; }
    run harness status
    [[ "$status" -eq 0 ]] || return 1
}

@test "dry run changes nothing in HOME" {
    mkdir -p "$HOME/.claude"
    echo "mine" > "$HOME/.claude/CLAUDE.md"
    echo '{"theme": "dark"}' > "$HOME/.claude/settings.json"
    before=$(snapshot "$HOME")
    run harness install --dry-run --force
    [[ "$status" -eq 0 ]] || return 1
    [[ "$output" == *"[dry-run] would link ~/.claude/skills/demo"* ]] || return 1
    [[ "$output" == *"[dry-run] would back up and replace ~/.claude/CLAUDE.md"* ]] || return 1
    [[ "$(snapshot "$HOME")" == "$before" ]] || { diff <(echo "$before") <(snapshot "$HOME"); return 1; }
}

@test "dry run takes the real run's decisions and reports only real changes" {
    mkdir -p "$HOME/.claude"
    echo "mine" > "$HOME/.claude/CLAUDE.md"
    run harness install --dry-run < /dev/null
    [[ "$output" == *"~/.claude/CLAUDE.md exists and differs (kept"* ]] || { echo "$output"; return 1; }
    [[ "$output" != *"would back up and replace ~/.claude/CLAUDE.md"* ]] || return 1

    harness install --force
    run harness install --dry-run
    [[ "$status" -eq 0 ]] || return 1
    [[ "$output" != *"[dry-run]"* ]] || { echo "$output"; return 1; }
}

@test "dry run skips a path that resolves to the source through a linked parent folder" {
    mkdir -p "$HOME/.claude"
    ln -s "$REPO/global/claude/agents" "$HOME/.claude/agents"
    run harness install --dry-run --force
    [[ "$status" -eq 0 ]] || return 1
    [[ "$output" != *"~/.claude/agents/git-ops.md"* ]] || { echo "$output"; return 1; }
}

@test "a file that can't be backed up stops the install and is never replaced or recorded" {
    mkdir -p "$HOME/.claude"
    echo "mine" > "$HOME/.claude/CLAUDE.md"
    chmod 000 "$HOME/.claude/CLAUDE.md"
    run harness install --force
    chmod 644 "$HOME/.claude/CLAUDE.md"
    [[ "$status" -ne 0 ]] || return 1
    [[ "$output" == *"could not back up ~/.claude/CLAUDE.md"* ]] || { echo "$output"; return 1; }
    [[ ! -L "$HOME/.claude/CLAUDE.md" ]] || return 1
    grep -qx "mine" "$HOME/.claude/CLAUDE.md" || return 1
    for manifest in "$HOME/.local/state/momotombo-harness/backups"/*/manifest.json; do
        [ -f "$manifest" ] || continue
        ! jq -e '.items | index(".claude/CLAUDE.md")' "$manifest" >/dev/null || return 1
    done
}

@test "settings that are not a JSON object are left unchanged, and an empty file counts as {}" {
    mkdir -p "$HOME/.claude"
    echo '[]' > "$HOME/.claude/settings.json"
    run harness install
    [[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
    [[ "$output" == *"settings.json is not a JSON object; left unchanged"* ]] || { echo "$output"; return 1; }
    [[ "$(cat "$HOME/.claude/settings.json")" == "[]" ]] || return 1

    : > "$HOME/.claude/settings.json"
    run harness install
    [[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
    jq -e '.model == "opus"' "$HOME/.claude/settings.json" >/dev/null || return 1
}

@test "conflicts are kept without --force and replaced with a backup with --force" {
    mkdir -p "$HOME/.codex"
    echo "my own instructions" > "$HOME/.codex/AGENTS.md"

    run harness install
    [[ "$output" == *"exists and differs"* ]] || return 1
    grep -q "my own instructions" "$HOME/.codex/AGENTS.md"

    run harness install --force
    [[ "$(readlink "$HOME/.codex/AGENTS.md")" == "$REPO/global/AGENTS.md" ]] || return 1
    backup=$(ls -d "$HOME/.local/state/momotombo-harness/backups"/*)
    grep -q "my own instructions" "$backup/.codex/AGENTS.md"
}

@test "settings merge keeps local keys and unions permissions; codex hooks merge too" {
    mkdir -p "$HOME/.claude" "$HOME/.codex"
    echo '{"model": "sonnet", "theme": "dark", "permissions": {"deny": ["Bash(rm *)"]}}' > "$HOME/.claude/settings.json"
    echo '{"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "notify"}]}]}}' > "$HOME/.codex/hooks.json"

    harness install

    run jq -e '.model == "opus" and .theme == "dark" and (.permissions.deny | sort) == ["Bash(rm *)", "Read(**/.env)"]' "$HOME/.claude/settings.json"
    [[ "$status" -eq 0 ]] || return 1
    run jq -e '.hooks.Stop[0].hooks[0].command == "notify" and .hooks.PreToolUse[0].matcher == "^Bash$"' "$HOME/.codex/hooks.json"
    [[ "$status" -eq 0 ]] || return 1
}

@test "invalid local settings are left untouched" {
    mkdir -p "$HOME/.claude"
    echo '{not json' > "$HOME/.claude/settings.json"
    run harness install
    [[ "$output" == *"not valid JSON; left unchanged"* ]] || return 1
    grep -q '{not json' "$HOME/.claude/settings.json"
}

@test "install prunes broken links from this harness and from legacy checkouts only" {
    mkdir -p "$HOME/.claude/skills" "$HOME/.codex/agents"
    ln -s "$REPO/skills/removed-skill" "$HOME/.claude/skills/removed-skill"
    ln -s "$HARNESS_LEGACY_DIRS/.codex/agents/old.toml" "$HOME/.codex/agents/old.toml"
    ln -s "/somewhere/else/x" "$HOME/.claude/skills/foreign"

    run harness install
    [[ "$status" -eq 0 ]] || return 1
    [[ ! -L "$HOME/.claude/skills/removed-skill" ]] || return 1
    [[ ! -L "$HOME/.codex/agents/old.toml" ]] || return 1
    [[ -L "$HOME/.claude/skills/foreign" ]] || return 1
}

@test "status reports missing and broken items" {
    run harness status
    [[ "$status" -ne 0 ]] || return 1
    [[ "$output" == *"not installed"* ]] || return 1
}

@test "undo restores replaced files and links" {
    mkdir -p "$HOME/.claude"
    echo "mine" > "$HOME/.claude/CLAUDE.md"
    echo '{"theme": "light"}' > "$HOME/.claude/settings.json"
    harness install --force

    run harness undo --yes
    [[ "$status" -eq 0 ]] || return 1
    [[ ! -L "$HOME/.claude/CLAUDE.md" ]] || return 1
    grep -q "mine" "$HOME/.claude/CLAUDE.md"
    run jq -e '.theme == "light" and (has("model") | not)' "$HOME/.claude/settings.json"
    [[ "$status" -eq 0 ]] || return 1
    ls -d "$HOME/.local/state/momotombo-harness/backups"/*.restored
}

@test "undo refuses without confirmation when not interactive" {
    mkdir -p "$HOME/.claude"
    echo "mine" > "$HOME/.claude/CLAUDE.md"
    harness install --force
    run harness undo < /dev/null
    [[ "$status" -ne 0 ]] || return 1
    [[ "$output" == *"pass --yes"* ]] || return 1
}

@test "validate passes on a well-formed harness and catches broken agents" {
    run harness validate
    [[ "$status" -eq 0 ]] || return 1

    printf -- '---\nname: bad\ndescription: x\nmodel: gpt-4\n---\n' > "$REPO/global/claude/agents/bad.md"
    run harness validate
    [[ "$status" -ne 0 ]] || return 1
    [[ "$output" == *"claude agent bad: 'model'"* ]] || return 1
}

@test "validate catches an agent that preloads a skill the harness doesn't ship" {
    printf -- '---\nname: git-ops\ndescription: Git\nmodel: haiku\nskills:\n  - demo\n---\nBody\n' > "$REPO/global/claude/agents/git-ops.md"
    run harness validate
    [[ "$output" != *"preloads missing skill"* ]] || return 1

    printf -- '---\nname: git-ops\ndescription: Git\nmodel: haiku\nskills:\n  - gone\n---\nBody\n' > "$REPO/global/claude/agents/git-ops.md"
    run harness validate
    [[ "$status" -ne 0 ]] || return 1
    [[ "$output" == *"claude agent git-ops: preloads missing skill 'gone'"* ]] || return 1
}

@test "validate catches momotombo-mode naming a missing file or leaving one unlisted" {
    mode="$REPO/skills/momotombo-mode"
    mkdir -p "$mode/playbooks" "$mode/principles"
    printf -- '---\nname: momotombo-mode\ndescription: Mode\nlicense: MIT\nmetadata:\n  version: "1.0.0"\n---\n`playbooks/bug-fix.md` `principles/smallest-change.md`\n' > "$mode/SKILL.md"
    echo "Use principles/smallest-change.md" > "$mode/playbooks/bug-fix.md"
    echo "# Smallest change" > "$mode/principles/smallest-change.md"
    run harness validate
    [[ "$status" -eq 0 ]] || { echo "$output"; return 1; }

    echo "See principles/gone.md" >> "$mode/playbooks/bug-fix.md"
    echo "# Orphan" > "$mode/principles/orphan.md"
    run harness validate
    [[ "$status" -ne 0 ]] || return 1
    [[ "$output" == *"skills/momotombo-mode: names principles/gone.md, which doesn't exist"* ]] || return 1
    [[ "$output" == *"skills/momotombo-mode: principles/orphan.md is not listed in SKILL.md"* ]] || return 1
}

@test "validate catches routing tables that drift from the agents' models" {
    printf -- '---\nname: git-ops\ndescription: Git\nmodel: sonnet\n---\nBody\n' > "$REPO/global/claude/agents/git-ops.md"
    harness codex-agents >/dev/null
    run harness validate
    [[ "$status" -ne 0 ]] || return 1
    [[ "$output" == *"global/AGENTS.md: routing table says git-ops runs on 'haiku' in Claude; its frontmatter says 'sonnet'"* ]] || return 1
    [[ "$output" == *"expected 'session model, medium'"* ]] || return 1

    printf -- '---\nname: planner\ndescription: Plan\nmodel: opus\n---\nBody\n' > "$REPO/global/claude/agents/planner.md"
    printf '| Agent | Claude | Codex |\n|---|---|---|\n| `git-ops` | sonnet | session model, medium |\n' > "$REPO/README.md"
    harness codex-agents >/dev/null
    run harness validate
    [[ "$output" == *"global/AGENTS.md: routing table has no row for agent planner"* ]] || return 1
    [[ "$output" == *"README.md: routing table has no row for agent planner"* ]] || return 1
    [[ "$output" != *"README.md: routing table says git-ops"* ]] || return 1
}

@test "validate reads only the routing table and catches unknown, duplicate, or missing entries" {
    printf '| Command | What | Notes |\n|---|---|---|\n| `git-ops` | not a routing row | x |\n\n| Agent | Claude | Codex |\n|---|---|---|\n| `git-ops` | haiku | gpt-6-luna, low |\n' > "$REPO/README.md"
    run harness validate
    [[ "$status" -eq 0 ]] || { echo "$output"; return 1; }

    printf '| Agent | Claude | Codex |\n|---|---|---|\n| `git-ops` | haiku | gpt-6-luna, low |\n| `git-ops` | haiku | gpt-6-luna, low |\n| `reveiwer` | sonnet | session model, medium |\n' > "$REPO/README.md"
    run harness validate
    [[ "$status" -ne 0 ]] || return 1
    [[ "$output" == *"README.md: routing table lists 'reveiwer', which has no global/claude/agents/reveiwer.md"* ]] || return 1
    [[ "$output" == *"README.md: routing table lists 'git-ops' more than once"* ]] || return 1

    rm "$REPO/global/AGENTS.md"
    run harness validate
    [[ "$status" -ne 0 ]] || return 1
    [[ "$output" == *"global/AGENTS.md: missing"* ]] || return 1
}

@test "the real repository passes validate" {
    run "$PROJECT_DIR/bin/harness" validate
    [[ "$status" -eq 0 ]] || return 1
}

@test "hook merge appends to existing events and never drops other tools' hooks" {
    mkdir -p "$HOME/.codex"
    echo '{"hooks": {"PreToolUse": [{"hooks": [{"type": "command", "command": "orca-hook"}]}]}}' > "$HOME/.codex/hooks.json"

    harness install
    harness install

    run jq -e '(.hooks.PreToolUse | length) == 2
        and .hooks.PreToolUse[0].hooks[0].command == "orca-hook"
        and .hooks.PreToolUse[1].matcher == "^Bash$"' "$HOME/.codex/hooks.json"
    [[ "$status" -eq 0 ]] || return 1
}

@test "an older copy of a harness hook is replaced, not duplicated" {
    mkdir -p "$HOME/.claude"
    echo '{"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "loop-stop.sh", "timeout": 3600}]}]}}' > "$REPO/global/claude/settings.json"
    echo '{"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "loop-stop.sh", "timeout": 5}]}, {"hooks": [{"type": "command", "command": "notify"}]}]}}' > "$HOME/.claude/settings.json"

    harness install

    run jq -e '[.hooks.Stop[].hooks[]] | (map(select(.command == "loop-stop.sh")) | map(.timeout)) == [3600] and (map(.command) | index("notify")) != null' "$HOME/.claude/settings.json"
    [[ "$status" -eq 0 ]] || { cat "$HOME/.claude/settings.json"; return 1; }
}

@test "a harness hook whose command changed is replaced, and one dropped from the settings is removed" {
    mkdir -p "$HOME/.claude"
    touch "$REPO/global/hooks/quality-gate.sh"
    echo '{"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "bash \"$HOME/.claude/hooks/loop-stop.sh\" --new"}]}]}}' > "$REPO/global/claude/settings.json"
    echo '{"hooks": {
        "Stop": [{"hooks": [{"type": "command", "command": "\"$HOME/.claude/hooks/loop-stop.sh\""}, {"type": "command", "command": "notify"}]}],
        "SessionStart": [{"hooks": [{"type": "command", "command": "\"$HOME/.claude/hooks/quality-gate.sh\""}]}]}}' > "$HOME/.claude/settings.json"

    harness install

    run jq -e '([.hooks.Stop[].hooks[].command] | sort) == (["bash \"$HOME/.claude/hooks/loop-stop.sh\" --new", "notify"] | sort)
        and (has("SessionStart") | not) and (.hooks | has("SessionStart") | not)' "$HOME/.claude/settings.json"
    [[ "$status" -eq 0 ]] || { cat "$HOME/.claude/settings.json"; return 1; }
}

@test "undo restores the newest of two backups made in the same second" {
    backups="$HOME/.local/state/momotombo-harness/backups"
    for name in 20260101_000000:older 20260101_000000-1:newer; do
        dir="$backups/${name%%:*}"
        mkdir -p "$dir/.claude"
        echo "${name#*:}" > "$dir/.claude/CLAUDE.md"
        echo '{"timestamp": "t", "operation": "install", "items": [".claude/CLAUDE.md"]}' > "$dir/manifest.json"
    done
    run harness undo --yes
    [[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
    grep -qx "newer" "$HOME/.claude/CLAUDE.md" || return 1
}

@test "skill packs skip comment and blank lines and read a last line without a newline" {
    mkdir -p "$TEST_TMP/bin"
    printf '#!/bin/sh\necho "$*" >> "%s/npx-calls"\n' "$TEST_TMP" > "$TEST_TMP/bin/npx"
    chmod +x "$TEST_TMP/bin/npx"
    printf '# packs from other authors\n\nowner/repo alpha' > "$REPO/global/skill-packs.txt"

    PATH="$TEST_TMP/bin:$PATH" run harness install
    [[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
    [[ "$(cat "$TEST_TMP/npx-calls")" == *"add owner/repo --skill alpha "* ]] || { cat "$TEST_TMP/npx-calls"; return 1; }
    ! grep -q -- "add #" "$TEST_TMP/npx-calls" || return 1
}

@test "codex-agents writes the skills a Claude agent preloads into its Codex instructions" {
    printf -- '---\nname: demo\ndescription: Demo skill\nlicense: MIT\nmetadata:\n  version: "1.0.0"\n---\n# Demo rules\n\nStage explicit paths.\n' > "$REPO/skills/demo/SKILL.md"
    printf -- '---\nname: git-ops\ndescription: Git\nmodel: haiku\nskills:\n  - demo\n---\nFollow the demo skill.\n' > "$REPO/global/claude/agents/git-ops.md"
    harness codex-agents
    toml="$REPO/global/codex/agents/git-ops.toml"
    [[ "$(cat "$toml")" == *"Follow the demo skill."*"~/.agents/skills/demo/"*"# Demo rules"*"Stage explicit paths."*"'''" ]] || { cat "$toml"; return 1; }
    [[ "$(cat "$toml")" != *"description: Demo skill"* ]] || { cat "$toml"; return 1; }
    run harness validate
    [[ "$output" != *"git-ops"*"drift"* ]] || { echo "$output"; return 1; }
}

@test "codex-agents gives a read-only sandbox to the agents whose tools can only read" {
    printf -- '---\nname: git-ops\ndescription: Git\ntools: Read, Grep, Glob\nmodel: haiku\n---\nBody\n' > "$REPO/global/claude/agents/git-ops.md"
    harness codex-agents
    grep -q '^sandbox_mode = "read-only"$' "$REPO/global/codex/agents/git-ops.toml" || return 1
    printf -- '---\nname: git-ops\ndescription: Git\ntools: Read, Bash\nmodel: haiku\n---\nBody\n' > "$REPO/global/claude/agents/git-ops.md"
    harness codex-agents
    ! grep -q '^sandbox_mode' "$REPO/global/codex/agents/git-ops.toml" || return 1
}

@test "validate rejects an agent that preloads a skill only the user may start" {
    printf -- '---\nname: demo\ndescription: Demo skill\ndisable-model-invocation: true\nlicense: MIT\nmetadata:\n  version: "1.0.0"\n---\nBody\n' > "$REPO/skills/demo/SKILL.md"
    run harness validate
    [[ "$status" -ne 0 && "$output" == *"skills/demo"*"agents/openai.yaml"* ]] || { echo "$output"; return 1; }
    mkdir -p "$REPO/skills/demo/agents"
    printf 'policy:\n  allow_implicit_invocation: false\n' > "$REPO/skills/demo/agents/openai.yaml"
    run harness validate
    [[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
    printf -- '---\nname: git-ops\ndescription: Git\nmodel: haiku\nskills:\n  - demo\n---\nBody\n' > "$REPO/global/claude/agents/git-ops.md"
    harness codex-agents
    run harness validate
    [[ "$status" -ne 0 && "$output" == *"git-ops: preloads 'demo', which has disable-model-invocation"* ]] || { echo "$output"; return 1; }
}

@test "only the user starts commit and open-pr, and git-ops still gets git-conventions" {
    for skill in commit open-pr; do
        grep -q '^disable-model-invocation: true$' "$PROJECT_DIR/skills/$skill/SKILL.md" || return 1
        grep -q '^agent: git-ops$' "$PROJECT_DIR/skills/$skill/SKILL.md" || return 1
        grep -q '^  allow_implicit_invocation: false$' "$PROJECT_DIR/skills/$skill/agents/openai.yaml" || return 1
    done
    ! grep -q '^disable-model-invocation' "$PROJECT_DIR/skills/git-conventions/SKILL.md" || return 1
    grep -q '^  - git-conventions$' "$PROJECT_DIR/global/claude/agents/git-ops.md" || return 1
    grep -q 'Conventional Commits in English' "$PROJECT_DIR/global/codex/agents/git-ops.toml" || return 1
}

@test "the reviewer can only read, in Claude and in Codex" {
    grep -q '^tools: Read, Grep, Glob$' "$PROJECT_DIR/global/claude/agents/reviewer.md" || return 1
    grep -q '^sandbox_mode = "read-only"$' "$PROJECT_DIR/global/codex/agents/reviewer.toml" || return 1
}

@test "codex-agents removes generated agents whose Claude agent is gone and keeps hand-written ones" {
    printf -- '---\nname: planner\ndescription: Plan\nmodel: opus\n---\nBody\n' > "$REPO/global/claude/agents/planner.md"
    harness codex-agents
    [[ -f "$REPO/global/codex/agents/planner.toml" ]] || return 1
    echo 'name = "hand"' > "$REPO/global/codex/agents/hand.toml"
    rm "$REPO/global/claude/agents/planner.md"

    run harness codex-agents
    [[ "$status" -eq 0 ]] || return 1
    [[ ! -e "$REPO/global/codex/agents/planner.toml" ]] || return 1
    [[ -f "$REPO/global/codex/agents/git-ops.toml" && -f "$REPO/global/codex/agents/hand.toml" ]] || return 1
}

@test "a symlinked settings file is replaced, never written through, and undo brings the link back" {
    mkdir -p "$HOME/.claude" "$HOME/dots"
    echo '{"theme": "dark"}' > "$HOME/dots/settings.json"
    ln -s "$HOME/dots/settings.json" "$HOME/.claude/settings.json"

    harness install
    [[ ! -L "$HOME/.claude/settings.json" ]] || return 1
    run jq -e '.theme == "dark" and .model == "opus"' "$HOME/.claude/settings.json"
    [[ "$status" -eq 0 ]] || return 1
    [[ "$(cat "$HOME/dots/settings.json")" == '{"theme": "dark"}' ]] || return 1

    harness undo --yes
    [[ "$(readlink "$HOME/.claude/settings.json")" == "$HOME/dots/settings.json" ]] || return 1
}

@test "a broken settings symlink is left alone" {
    mkdir -p "$HOME/.claude"
    ln -s "$HOME/gone/settings.json" "$HOME/.claude/settings.json"
    run harness install
    [[ "$output" == *"broken symlink; left unchanged"* ]] || return 1
    [[ ! -e "$HOME/gone" ]] || return 1
}

@test "an install that fails midway still leaves a restorable backup" {
    mkdir -p "$HOME/.claude" "$HOME/.codex"
    echo "mine" > "$HOME/.claude/CLAUDE.md"
    chmod 555 "$HOME/.codex"   # linking ~/.codex/AGENTS.md fails right after CLAUDE.md was backed up
    run harness install --force
    chmod 755 "$HOME/.codex"
    [[ "$status" -ne 0 ]] || return 1

    run harness undo --yes
    [[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
    grep -qx "mine" "$HOME/.claude/CLAUDE.md" || return 1
}

@test "undo skips a newer backup folder that has no manifest" {
    mkdir -p "$HOME/.claude"
    echo "mine" > "$HOME/.claude/CLAUDE.md"
    harness install --force
    mkdir -p "$HOME/.local/state/momotombo-harness/backups/99999999_999999"

    run harness undo --yes
    [[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
    grep -qx "mine" "$HOME/.claude/CLAUDE.md" || return 1
}

@test "install refuses a CODEX_HOME outside HOME" {
    CODEX_HOME="$TEST_TMP/elsewhere" run harness install
    [[ "$status" -ne 0 ]] || return 1
    [[ "$output" == *"must be inside \$HOME"* ]] || return 1
}

@test "install doesn't delete sources reached through a linked parent folder" {
    mkdir -p "$HOME/.claude"
    ln -s "$REPO/global/claude/agents" "$HOME/.claude/agents"
    run harness install --force
    [[ "$status" -eq 0 ]] || return 1
    [[ -f "$REPO/global/claude/agents/git-ops.md" && ! -L "$REPO/global/claude/agents/git-ops.md" ]] || return 1
}

@test "install keeps backups outside the checkout, and undo still restores an old in-checkout backup" {
    mkdir -p "$HOME/.claude"
    echo "mine" > "$HOME/.claude/CLAUDE.md"
    harness install --force
    [[ ! -e "$REPO/.backup" ]] || return 1
    [[ -f "$(ls -d "$HOME/.local/state/momotombo-harness/backups"/*)/manifest.json" ]] || return 1

    mkdir -p "$REPO/.backup"
    mv "$HOME/.local/state/momotombo-harness/backups"/* "$REPO/.backup/"
    run harness undo --yes
    [[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
    grep -qx "mine" "$HOME/.claude/CLAUDE.md" || return 1
}

@test "doctor warns about a PATH without ~/.local/bin" {
    PATH="/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin" run harness doctor
    [[ "$output" == *"~/.local/bin is not on PATH"* ]] || { echo "$output"; return 1; }

    PATH="$HOME/.local/bin:/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin" run harness doctor
    [[ "$output" == *"~/.local/bin is on PATH"* ]] || return 1
}

@test "doctor reports whether the stall watcher is enabled" {
    harness install
    run harness doctor
    [[ "$output" == *"Claude stall watcher not enabled (run: harness install)"* ]] || { echo "$output"; return 1; }

    echo '{"hooks": {"PostToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "stall-watch.sh", "asyncRewake": true, "timeout": 14400}]}]}}' > "$REPO/global/claude/settings.json"
    harness install
    run harness doctor
    [[ "$output" == *"Claude stall watcher enabled"* && "$output" != *"stall watcher not enabled"* ]] || { echo "$output"; return 1; }
}

@test "validate requires a license and a semver metadata.version on every skill" {
    printf -- '---\nname: demo\ndescription: Demo skill\n---\nBody\n' > "$REPO/skills/demo/SKILL.md"
    run harness validate
    [[ "$status" -ne 0 ]] || return 1
    [[ "$output" == *"skills/demo: missing 'license'"* ]] || return 1
    [[ "$output" == *"skills/demo: missing 'metadata.version' (semver)"* ]] || return 1

    printf -- '---\nname: demo\ndescription: Demo skill\nlicense: MIT\nmetadata:\n  author: x\n  version: "1.2.0"\n---\nBody\n' > "$REPO/skills/demo/SKILL.md"
    run harness validate
    [[ "$output" != *"skills/demo"* ]] || { echo "$output"; return 1; }
}

@test "undo restores a legacy in-checkout backup when the new backup folder was never created" {
    mkdir -p "$HOME/.claude"
    echo "mine" > "$HOME/.claude/CLAUDE.md"
    harness install --force
    mkdir -p "$REPO/.backup"
    mv "$HOME/.local/state/momotombo-harness/backups"/* "$REPO/.backup/"
    rm -rf "$HOME/.local/state"

    run harness undo --yes
    [[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
    grep -qx "mine" "$HOME/.claude/CLAUDE.md" || return 1
}

@test "undo explains when there is no backup anywhere" {
    run harness undo --yes
    [[ "$status" -ne 0 ]] || return 1
    [[ "$output" == *"no backup to restore"* ]] || return 1
}

@test "backups are readable only by their owner" {
    mkdir -p "$HOME/.claude"
    echo "mine" > "$HOME/.claude/CLAUDE.md"
    harness install --force
    [[ "$(stat -f %Lp "$HOME/.local/state/momotombo-harness/backups")" == 700 ]] || return 1
    [[ "$(stat -f %Lp "$(ls -d "$HOME/.local/state/momotombo-harness/backups"/*)")" == 700 ]] || return 1
}

@test "doctor finishes even when a tool prints no version" {
    mkdir -p "$TEST_TMP/bin"
    printf '#!/bin/bash\necho dev-build\n' > "$TEST_TMP/bin/codex"
    printf '#!/bin/bash\nexit 3\n' > "$TEST_TMP/bin/gh"
    chmod +x "$TEST_TMP/bin/codex" "$TEST_TMP/bin/gh"
    PATH="$TEST_TMP/bin:$PATH" run harness doctor
    [[ "$output" == *"Links"* ]] || { echo "$output"; return 1; }
    [[ "$output" == *"Settings"* ]] || return 1
}

@test "validate rejects a skill version under another key or with a mismatched quote" {
    printf -- '---\nname: demo\ndescription: Demo skill\nlicense: MIT\nother:\n  version: "1.0.0"\nmetadata:\n  author: x\n---\nBody\n' > "$REPO/skills/demo/SKILL.md"
    run harness validate
    [[ "$output" == *"skills/demo: missing 'metadata.version' (semver)"* ]] || return 1

    printf -- '---\nname: demo\ndescription: Demo skill\nlicense: MIT\nmetadata:\n  version: "1.0.0\n---\nBody\n' > "$REPO/skills/demo/SKILL.md"
    run harness validate
    [[ "$output" == *"skills/demo: missing 'metadata.version' (semver)"* ]] || return 1
}

@test "without Codex, install and doctor skip its links and hook instead of failing" {
    rmdir "$CODEX_HOME"
    mkdir -p "$TEST_TMP/bin" && ln -s "$(command -v jq)" "$TEST_TMP/bin/jq"
    export PATH="$TEST_TMP/bin:/usr/bin:/bin"   # no codex command
    run harness install
    [[ "$status" -eq 0 ]] || return 1
    [[ "$output" == *"Codex not found; its links and hooks were skipped"* ]] || return 1
    [[ ! -e "$CODEX_HOME" ]] || return 1
    [[ "$(readlink "$HOME/.claude/CLAUDE.md")" == "$REPO/global/AGENTS.md" ]] || return 1
    run harness doctor
    [[ "$output" == *"Codex not installed; its links and guard hook are skipped"* ]] || return 1
    [[ "$output" != *".codex"* ]] || { echo "$output"; return 1; }
    [[ "$output" == *"links installed"* && "$output" != *"need attention"* ]] || { echo "$output"; return 1; }
}

@test "a codex command on PATH counts as Codex installed, even before ~/.codex exists" {
    rmdir "$CODEX_HOME"
    mkdir -p "$TEST_TMP/bin" && ln -s "$(command -v jq)" "$TEST_TMP/bin/jq"
    printf '#!/bin/bash\n' > "$TEST_TMP/bin/codex" && chmod +x "$TEST_TMP/bin/codex"
    export PATH="$TEST_TMP/bin:/usr/bin:/bin"
    run harness install
    [[ "$status" -eq 0 ]] || return 1
    [[ "$(readlink "$CODEX_HOME/AGENTS.md")" == "$REPO/global/AGENTS.md" ]] || return 1
    jq -e '.hooks.PreToolUse[0].hooks[0].command == "guard-bash.sh"' "$CODEX_HOME/hooks.json" >/dev/null || return 1
}

@test "install adds missing skill packs for both tools through a pinned skills CLI, and skips installed ones" {
    mkdir -p "$TEST_TMP/bin"
    printf '#!/bin/sh\necho "$*" >> "%s/npx-calls"\n' "$TEST_TMP" > "$TEST_TMP/bin/npx"
    chmod +x "$TEST_TMP/bin/npx"
    echo "owner/repo alpha beta" > "$REPO/global/skill-packs.txt"

    PATH="$TEST_TMP/bin:$PATH" run harness install
    [[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
    grep -q -- "skills@1.8.1 add owner/repo --skill alpha --skill beta -g -a claude-code -a codex -y" "$TEST_TMP/npx-calls" || return 1

    for home in "$HOME/.agents" "$HOME/.claude"; do
        for skill in alpha beta; do mkdir -p "$home/skills/$skill" && echo x > "$home/skills/$skill/SKILL.md"; done
    done
    rm "$TEST_TMP/npx-calls"
    PATH="$TEST_TMP/bin:$PATH" run harness install
    [[ ! -f "$TEST_TMP/npx-calls" ]] || { cat "$TEST_TMP/npx-calls"; return 1; }

    rm -r "$HOME/.agents/skills/beta"
    PATH="$TEST_TMP/bin:$PATH" run harness install
    grep -q -- "--skill beta" "$TEST_TMP/npx-calls" && ! grep -q -- "--skill alpha" "$TEST_TMP/npx-calls" || return 1
}

@test "check --fast --list picks the suites that cover the changed files" {
    git -C "$REPO" init -q
    mkdir -p "$REPO/tests"
    touch "$REPO/tests/hooks.bats" "$REPO/tests/gate.bats" "$REPO/tests/init.bats" "$REPO/tests/harness.bats" "$REPO/tests/loop.bats"
    run harness check --fast --list
    [[ "$output" == *"tests/gate.bats"* && "$output" == *"tests/harness.bats"* ]] || { echo "$output"; return 1; }

    git -C "$REPO" add -A
    git -C "$REPO" -c user.email=t@t -c user.name=t commit -qm base
    run harness check --fast --list
    [[ "$status" -eq 0 && -z "$output" ]] || { echo "clean tree selected: $output"; return 1; }

    echo "# change" >> "$REPO/global/hooks/guard-bash.sh"
    echo "# doc" > "$REPO/project/docs/new.md"
    run harness check --fast --list
    [[ "$output" == $'tests/gate.bats\ntests/hooks.bats\ntests/init.bats' ]] || { echo "$output"; return 1; }
}

@test "check --fast skips deleted suites, and a change to bin/harness runs the gate suite" {
    git -C "$REPO" init -q
    mkdir -p "$REPO/tests"
    touch "$REPO/tests/harness.bats" "$REPO/tests/init.bats" "$REPO/tests/loop.bats" "$REPO/tests/gate.bats"
    git -C "$REPO" add -A
    git -C "$REPO" -c user.email=t@t -c user.name=t commit -qm base

    git -C "$REPO" rm -q tests/loop.bats
    run harness check --fast --list
    [[ "$status" -eq 0 && -z "$output" ]] || { echo "$output"; return 1; }

    echo "# change" >> "$REPO/bin/harness"
    run harness check --fast --list
    [[ "$output" == $'tests/gate.bats\ntests/harness.bats\ntests/init.bats' ]] || { echo "$output"; return 1; }
}

@test "check --help and loop --help print the help" {
    run harness check --help
    [[ "$status" -eq 0 && "$output" == *"harness check [--fast] [--list]"* ]] || { echo "$output"; return 1; }
    run harness loop --help
    [[ "$status" -eq 0 && "$output" == *"harness loop start"* ]] || { echo "$output"; return 1; }
}

@test "mode is light by default, switches, and shows when MOMOTOMBO_GATE overrides it" {
    unset MOMOTOMBO_GATE
    run harness mode
    [[ "$status" -eq 0 && "$output" == "light: "* ]] || { echo "$output"; return 1; }
    run harness mode strict
    [[ "$status" -eq 0 && "$output" == "strict: "* ]] || { echo "$output"; return 1; }
    [[ "$(cat "$HOME/.local/state/momotombo-harness/mode")" == strict ]] || return 1
    MOMOTOMBO_GATE=off run harness mode status
    [[ "$output" == "strict: "*"MOMOTOMBO_GATE=off is set and wins"* ]] || { echo "$output"; return 1; }
    run harness mode light
    [[ "$output" == "light: "* ]] || { echo "$output"; return 1; }
    run harness mode turbo
    [[ "$status" -ne 0 && "$output" == *"unknown mode: turbo"* ]] || return 1
    run harness mode light extra
    [[ "$status" -ne 0 ]] || return 1
}

@test "install keeps the chosen mode and doctor reports it" {
    harness mode strict
    harness install
    [[ "$(cat "$HOME/.local/state/momotombo-harness/mode")" == strict ]] || return 1
    run harness doctor
    [[ "$output" == *"mode strict: "* ]] || { echo "$output"; return 1; }
}

@test "install drops the retired comment guard from an existing setup, and doctor flags it until then" {
    harness install
    echo '{"hooks": {"PostToolUse": [{"matcher": "Edit", "hooks": [{"type": "command", "command": "\"$HOME/.claude/hooks/comment-guard.sh\""}, {"type": "command", "command": "mine"}]}]}}' > "$HOME/.claude/settings.json"
    echo '{"hooks": {"PostToolUse": [{"matcher": "Edit", "hooks": [{"type": "command", "command": "bash \"$HOME/.codex/hooks/comment-guard.sh\""}]}]}}' > "$HOME/.codex/hooks.json"
    for home in .claude .codex; do ln -s "$REPO/global/hooks/comment-guard.sh" "$HOME/$home/hooks/comment-guard.sh"; done
    run harness doctor
    [[ "$status" -ne 0 && "$output" == *"settings.json still runs comment-guard.sh"* && "$output" == *"hooks.json still runs comment-guard.sh"* ]] || { echo "$output"; return 1; }

    run harness install
    [[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
    [[ "$(jq -c '[.hooks.PostToolUse[].hooks[].command]' "$HOME/.claude/settings.json")" == '["mine"]' ]] || return 1
    ! grep -q comment-guard "$HOME/.codex/hooks.json" || return 1
    [[ ! -L "$HOME/.claude/hooks/comment-guard.sh" && ! -L "$HOME/.codex/hooks/comment-guard.sh" ]] || return 1
    run harness doctor
    [[ "$output" != *"still runs"* ]] || { echo "$output"; return 1; }
}

@test "install removes the global skills and plugins that moved to projects, keeps the user's own, and undo restores them" {
    mkdir -p "$TEST_TMP/bin" "$HOME/.agents/skills" "$HOME/.claude/skills"
    printf '#!/bin/sh\necho "$*" >> "%s/npx-calls"\n[ "$3" != remove ] || rm -rf "$HOME/.agents/skills/$4" "$HOME/.claude/skills/$4"\n' "$TEST_TMP" > "$TEST_TMP/bin/npx"
    chmod +x "$TEST_TMP/bin/npx"
    for skill in apple-design write-swift appllama-usage animate; do
        mkdir "$HOME/.agents/skills/$skill"
        echo "$skill" > "$HOME/.agents/skills/$skill/SKILL.md"
        ln -s "../../.agents/skills/$skill" "$HOME/.claude/skills/$skill"
    done
    # appllama-usage comes from a fork and write-swift isn't in the lock: both are the user's.
    echo '{"version": 3, "skills": {"apple-design": {"source": "emilkowalski/skills"}, "animate": {"source": "emilkowalski/skills"}, "appllama-usage": {"source": "me/fork"}}}' > "$HOME/.agents/.skill-lock.json"
    echo '{"enabledPlugins": {"expo@claude-plugins-official": true, "skills@swmansion": false, "mine@x": true}}' > "$HOME/.claude/settings.json"
    export PATH="$TEST_TMP/bin:$PATH"

    run harness doctor
    [[ "$output" == *"apple-design is still installed for every project"* && "$output" == *"expo@claude-plugins-official is still installed"* && "$output" != *"write-swift is still"* ]] || { echo "$output"; return 1; }
    before=$(snapshot "$HOME")
    run harness install --dry-run
    [[ "$output" == *"would remove the global skill apple-design"* && "$(snapshot "$HOME")" == "$before" ]] || { echo "$output"; return 1; }

    run harness install
    [[ "$status" -eq 0 && "$output" == *"run 'harness init' in each Expo"* ]] || { echo "$output"; return 1; }
    [[ "$(cat "$TEST_TMP/npx-calls")" == "-y skills@1.8.1 remove apple-design -g -y" ]] || { cat "$TEST_TMP/npx-calls"; return 1; }
    [[ ! -e "$HOME/.agents/skills/apple-design" && -f "$HOME/.claude/skills/write-swift/SKILL.md" && -f "$HOME/.claude/skills/appllama-usage/SKILL.md" && -f "$HOME/.claude/skills/animate/SKILL.md" ]] || return 1
    jq -e '.enabledPlugins == {"skills@swmansion": false, "mine@x": true}' "$HOME/.claude/settings.json" || return 1
    run harness doctor
    [[ "$output" != *"is still installed for every project"* ]] || { echo "$output"; return 1; }
    run harness install
    [[ "$output" != *"harness init"* && "$output" != *"Backup saved"* ]] || { echo "$output"; return 1; }

    run harness undo --yes
    [[ "$status" -eq 0 && "$(cat "$HOME/.claude/skills/apple-design/SKILL.md")" == apple-design ]] || { echo "$output"; return 1; }
}

@test "the real packs never list a retired skill globally, and each retired one that moved is a project skill" {
    global="$PROJECT_DIR/global/skill-packs.txt"
    project="$PROJECT_DIR/project/skill-packs.txt"
    for skill in emil-design-eng apple-design write-swift kotlin-tooling-java-to-kotlin appllama-app-design-skill appllama-usage; do
        ! grep -qw -- "$skill" "$global" || { echo "$skill"; return 1; }
        grep -q "\"[^\"]* $skill\"" "$PROJECT_DIR/bin/harness" || { echo "$skill"; return 1; }
    done
    for skill in write-swift kotlin-tooling-java-to-kotlin appllama-app-design-skill appllama-usage; do
        grep -qw -- "$skill" "$project" || { echo "$skill"; return 1; }
    done
    jq -e 'has("enabledPlugins") | not' "$PROJECT_DIR/global/claude/settings.json" || return 1
}
