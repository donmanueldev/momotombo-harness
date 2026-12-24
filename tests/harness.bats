#!/usr/bin/env bats
# Tests for bin/harness global-layer commands, run against a fake HOME and a fake harness checkout.

setup_file() {
    "$BATS_TEST_DIRNAME/../bin/harness" help >/dev/null # builds the CLI once, before any test copies it
}

setup() {
    PROJECT_DIR="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    TEST_TMP="$(cd "$(mktemp -d)" && pwd -P)"
    export HOME="$TEST_TMP/home"
    unset XDG_STATE_HOME HARNESS_BACKUP_DIR # keep backups inside the fake HOME
    export CODEX_HOME="$HOME/.codex"
    REPO="$TEST_TMP/harness"
    mkdir -p "$HOME" "$CODEX_HOME" "$REPO/bin" "$REPO/skills/demo" "$REPO/global/claude/agents" "$REPO/global/codex/agents" \
             "$REPO/global/claude/rules" "$REPO/global/codex/rules"
    cp "$PROJECT_DIR/bin/harness" "$REPO/bin/harness"
    cp -R "$PROJECT_DIR/.build" "$REPO/.build"
    cp -R "$PROJECT_DIR/project" "$REPO/project"
    printf -- '---\nname: demo\ndescription: Demo skill\nlicense: MIT\nmetadata:\n  version: "1.0.0"\n---\nBody\n' > "$REPO/skills/demo/SKILL.md"
    printf -- '---\nname: git-ops\ndescription: Git\nmodel: haiku\n---\nBody\n' > "$REPO/global/claude/agents/git-ops.md"
    "$REPO/bin/harness" codex-agents >/dev/null
    printf '# global\n\n| Task | Agent | Claude | Codex |\n|---|---|---|---|\n| Commits | `git-ops` | haiku | gpt-6-luna, low |\n' > "$REPO/README.md"
    echo '# global' > "$REPO/global/AGENTS.md"
    echo "# pr rules" > "$REPO/global/claude/rules/pr-titles.md"
    echo 'prefix_rule(pattern=["git", "push", "--force"], decision="forbidden")' > "$REPO/global/codex/rules/momotombo.rules"
    echo '{"model": "opus", "permissions": {"deny": ["Read(**/.env)"]}}' > "$REPO/global/claude/settings.json"
}

teardown() {
    rm -rf "$TEST_TMP"
}

harness() {
    "$REPO/bin/harness" "$@"
}

# Root ignores file permissions, and a cloud session runs as root: there, drop to a plain user.
unprivileged_harness() {
    if [ "$(id -u)" -ne 0 ]; then harness "$@"; return; fi
    chown -R 65534:65534 "$TEST_TMP"
    setpriv --reuid=65534 --regid=65534 --clear-groups "$REPO/bin/harness" "$@"
}

snapshot() {
    find "$1" | LC_ALL=C sort | while IFS= read -r path; do
        if [ -L "$path" ]; then echo "$path -> $(readlink "$path")"
        elif [ -f "$path" ]; then echo "$path $(cksum < "$path")"
        else echo "$path"
        fi
    done
}

@test "install links skills for both agents, instructions, agents, and rules, and adds no hooks" {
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
    [[ ! -e "$HOME/.claude/hooks" && ! -e "$HOME/.codex/hooks" && ! -e "$HOME/.codex/hooks.json" ]] || return 1
    jq -e 'has("hooks") | not' "$HOME/.claude/settings.json" >/dev/null || return 1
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
    run unprivileged_harness install --force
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

@test "settings merge keeps local keys and unions permissions; codex hooks stay" {
    mkdir -p "$HOME/.claude" "$HOME/.codex"
    echo '{"model": "sonnet", "theme": "dark", "permissions": {"deny": ["Bash(rm *)"]}}' > "$HOME/.claude/settings.json"
    echo '{"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "notify"}]}]}}' > "$HOME/.codex/hooks.json"

    harness install

    run jq -e '.model == "opus" and .theme == "dark" and (.permissions.deny | sort) == ["Bash(rm *)", "Read(**/.env)"]' "$HOME/.claude/settings.json"
    [[ "$status" -eq 0 ]] || return 1
    run jq -e '. == {hooks: {Stop: [{hooks: [{type: "command", command: "notify"}]}]}}' "$HOME/.codex/hooks.json"
    [[ "$status" -eq 0 ]] || return 1
}

@test "invalid local settings are left untouched" {
    mkdir -p "$HOME/.claude"
    echo '{not json' > "$HOME/.claude/settings.json"
    run harness install
    [[ "$output" == *"not valid JSON; left unchanged"* ]] || return 1
    grep -q '{not json' "$HOME/.claude/settings.json"
}

@test "install prunes broken links from this harness only" {
    mkdir -p "$HOME/.claude/skills" "$HOME/.codex/agents"
    ln -s "$REPO/skills/removed-skill" "$HOME/.claude/skills/removed-skill"
    ln -s "$REPO/global/codex/agents/old.toml" "$HOME/.codex/agents/old.toml"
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
    [[ "$output" == *"README.md: routing table says git-ops runs on 'haiku' in Claude; its frontmatter says 'sonnet'"* ]] || return 1
    [[ "$output" == *"expected 'session model, medium'"* ]] || return 1

    printf -- '---\nname: planner\ndescription: Plan\nmodel: opus\n---\nBody\n' > "$REPO/global/claude/agents/planner.md"
    printf '| Agent | Claude | Codex |\n|---|---|---|\n| `git-ops` | sonnet | session model, medium |\n' > "$REPO/README.md"
    harness codex-agents >/dev/null
    run harness validate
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

@test "install leaves other tools' hooks alone, even ones named like a retired hook" {
    mkdir -p "$HOME/.claude" "$HOME/.codex"
    mine='{"hooks": {"PreToolUse": [{"hooks": [{"type": "command", "command": "orca-hook"}]}],
        "PostToolUse": [{"matcher": "Edit", "hooks": [{"type": "command", "command": "~/other-tool/format-on-edit.sh"}, {"type": "command", "command": "~/.claude/hooks/my-guard-bash.sh"}]}],
        "Stop": [{"hooks": [{"type": "prompt", "prompt": "done?"}]}]}}'
    echo "$mine" > "$HOME/.claude/settings.json"
    echo "$mine" > "$HOME/.codex/hooks.json"

    harness install

    for file in "$HOME/.claude/settings.json" "$HOME/.codex/hooks.json"; do
        jq -e --argjson mine "$mine" '.hooks == $mine.hooks' "$file" >/dev/null || { cat "$file"; return 1; }
    done
    run harness doctor
    [[ "$output" == *"no retired harness hooks"* ]] || { echo "$output"; return 1; }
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
    run unprivileged_harness install --force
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

@test "install keeps backups outside the checkout, and undo restores them" {
    mkdir -p "$HOME/.claude"
    echo "mine" > "$HOME/.claude/CLAUDE.md"
    harness install --force
    [[ -z "$(find "$REPO" -name manifest.json)" ]] || return 1
    [[ -f "$(ls -d "$HOME/.local/state/momotombo-harness/backups"/*)/manifest.json" ]] || return 1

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

@test "undo explains when there is no backup anywhere" {
    run harness undo --yes
    [[ "$status" -ne 0 ]] || return 1
    [[ "$output" == *"no backup to restore"* ]] || return 1
}

@test "backups are readable only by their owner" {
    mkdir -p "$HOME/.claude"
    echo "mine" > "$HOME/.claude/CLAUDE.md"
    harness install --force
    for dir in "$HOME/.local/state/momotombo-harness/backups" "$HOME/.local/state/momotombo-harness/backups"/*; do
        # shellcheck disable=SC2012 # the mode, the same way on macOS and Linux
        [[ "$(ls -ld "$dir" | cut -c1-10)" == drwx------ ]] || { ls -ld "$dir"; return 1; }
    done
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

@test "without Codex, install and doctor skip its links instead of failing" {
    rmdir "$CODEX_HOME"
    mkdir -p "$TEST_TMP/bin" && ln -s "$(command -v jq)" "$TEST_TMP/bin/jq"
    export PATH="$TEST_TMP/bin:/usr/bin:/bin"   # no codex command
    run harness install
    [[ "$status" -eq 0 ]] || return 1
    [[ "$output" == *"Codex not found; its links were skipped"* ]] || return 1
    [[ ! -e "$CODEX_HOME" ]] || return 1
    [[ "$(readlink "$HOME/.claude/CLAUDE.md")" == "$REPO/global/AGENTS.md" ]] || return 1
    run harness doctor
    [[ "$output" == *"Codex not installed; its links are skipped"* ]] || return 1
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
    touch "$REPO/tests/codex.bats" "$REPO/tests/init.bats" "$REPO/tests/harness.bats"
    run harness check --fast --list
    [[ "$output" == *"tests/init.bats"* && "$output" == *"tests/harness.bats"* ]] || { echo "$output"; return 1; }

    git -C "$REPO" add -A
    git -C "$REPO" -c user.email=t@t -c user.name=t commit -qm base
    run harness check --fast --list
    [[ "$status" -eq 0 && -z "$output" ]] || { echo "clean tree selected: $output"; return 1; }

    echo "# change" >> "$REPO/global/codex/rules/momotombo.rules"
    echo "# doc" > "$REPO/project/docs/new.md"
    run harness check --fast --list
    [[ "$output" == $'tests/codex.bats\ntests/init.bats' ]] || { echo "$output"; return 1; }
}

@test "check --fast skips deleted suites, and a change to bin/harness runs the CLI suites" {
    git -C "$REPO" init -q
    mkdir -p "$REPO/tests"
    touch "$REPO/tests/harness.bats" "$REPO/tests/init.bats" "$REPO/tests/old.bats"
    git -C "$REPO" add -A
    git -C "$REPO" -c user.email=t@t -c user.name=t commit -qm base

    git -C "$REPO" rm -q tests/old.bats
    run harness check --fast --list
    [[ "$status" -eq 0 && -z "$output" ]] || { echo "$output"; return 1; }

    echo "More" >> "$REPO/skills/demo/SKILL.md"
    run harness check --fast --list
    [[ "$output" == "tests/harness.bats" ]] || { echo "$output"; return 1; }

    echo "# change" >> "$REPO/bin/harness"
    run harness check --fast --list
    [[ "$output" == $'tests/harness.bats\ntests/init.bats' ]] || { echo "$output"; return 1; }

    git -C "$REPO" checkout -q bin/harness skills
    mkdir -p "$REPO/internal/cli"
    echo "package cli" > "$REPO/internal/cli/new.go"
    touch -t 200001010000 "$REPO/internal/cli/new.go" "$REPO/internal/cli" "$REPO/internal" # older than the build
    run harness check --fast --list
    [[ "$output" == $'tests/harness.bats\ntests/init.bats' ]] || { echo "$output"; return 1; }
}

@test "the command builds itself when its source changes, and only then" {
    mkdir -p "$REPO/cmd/harness"
    printf 'module example.com/x\n\ngo 1.23\n' > "$REPO/go.mod"
    printf 'package main\n\nfunc main() { println("first") }\n' > "$REPO/cmd/harness/main.go"
    rm -r "$REPO/.build"
    run harness
    [[ "$status" -eq 0 && "$output" == first ]] || { echo "$output"; return 1; }

    echo "not a program" > "$REPO/.build/marker"
    run harness
    [[ "$output" == first && "$(ls "$REPO/.build")" == $'harness\nmarker' ]] || { echo "$output"; return 1; }

    printf 'package main\n\nfunc main() { println("second") }\n' > "$REPO/cmd/harness/main.go"
    touch -t 203001010000 "$REPO/cmd/harness/main.go"
    run harness
    [[ "$output" == second ]] || { echo "$output"; return 1; }

    # A source that doesn't compile stops the command, instead of running the old build.
    echo "broken" > "$REPO/cmd/harness/main.go"
    touch -t 203001010000 "$REPO/cmd/harness/main.go"
    run harness
    [[ "$status" -ne 0 && "$output" != *second* ]] || { echo "$output"; return 1; }
}

@test "a source that changes while it builds is built again, and the caller's Go settings don't count" {
    mkdir -p "$REPO/cmd/harness" "$TEST_TMP/bin"
    printf 'module example.com/x\n\ngo 1.23\n' > "$REPO/go.mod"
    printf 'package main\n\nfunc main() { println("first") }\n' > "$REPO/cmd/harness/main.go"
    # This go saves another version of the source right after it compiles the first one.
    printf '#!/bin/bash\n"%s" "$@" || exit 1\n[ -e "%s/done" ] || { touch "%s/done"; sed -i.bak s/first/second/ cmd/harness/main.go; rm cmd/harness/main.go.bak; }\n' "$(command -v go)" "$TEST_TMP" "$TEST_TMP" > "$TEST_TMP/bin/go"
    chmod +x "$TEST_TMP/bin/go"
    printf 'go 1.23\n' > "$TEST_TMP/go.work"
    rm -r "$REPO/.build"
    GOOS=plan9 PATH="$TEST_TMP/bin:$PATH" run harness
    [[ "$output" == first ]] || { echo "$output"; return 1; }
    PATH="$TEST_TMP/bin:$PATH" run harness
    [[ "$output" == second && "$(ls "$REPO/.build")" == harness ]] || { echo "$output"; ls "$REPO/.build"; return 1; }
}

@test "check says that Go is missing instead of failing in silence" {
    mkdir -p "$TEST_TMP/bin"
    for tool in bash dirname readlink find git; do ln -s "$(command -v "$tool")" "$TEST_TMP/bin/$tool"; done
    cp "$PROJECT_DIR/go.mod" "$REPO/go.mod"
    touch -t 200001010000 "$REPO/go.mod" # older than the build
    PATH="$TEST_TMP/bin" run "$REPO/bin/harness" check --fast
    [[ "$status" -eq 1 && "$output" == *"go is required (brew install go)"* ]] || { echo "$output"; return 1; }
}

@test "install works when HOME ends in a slash, and says when it can't read the settings" {
    HOME="$HOME/" run harness install
    [[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
    [ "$(id -u)" -ne 0 ] || return 0 # root reads everything
    chmod 000 "$HOME/.claude/settings.json"
    run harness install
    chmod 600 "$HOME/.claude/settings.json"
    [[ "$status" -ne 0 && "$output" == *"ermission denied"* ]] || { echo "$output"; return 1; }
}

@test "hold goes on with the other repositories when it can't write one" {
    for repo in a b c; do mkdir -p "$HOME/BN/$repo"; git -C "$HOME/BN/$repo" init -q; done
    touch "$HOME/BN/a/.claude"
    run harness hold --apply
    [[ "$status" -eq 1 && "$output" == *"1 of 4 still have no ask rules"* ]] || { echo "$output"; return 1; }
    [[ -f "$HOME/BN/b/.claude/settings.local.json" && -f "$HOME/BN/c/.claude/settings.local.json" ]] || return 1
}

@test "without Go, a build that is up to date still runs, and a missing one says what to install" {
    # Only what the launcher needs, so no Go of this machine is on the PATH.
    mkdir -p "$TEST_TMP/bin"
    for tool in bash dirname readlink find git; do ln -s "$(command -v "$tool")" "$TEST_TMP/bin/$tool"; done
    PATH="$TEST_TMP/bin" run "$REPO/bin/harness" help
    [[ "$status" -eq 0 ]] || { echo "$output"; return 1; }

    rm -r "$REPO/.build"
    PATH="$TEST_TMP/bin" run "$REPO/bin/harness" help
    [[ "$status" -eq 1 && "$output" == *"needs Go"*"brew install go"* ]] || { echo "$output"; return 1; }
}

@test "check --help prints the help, and the retired commands are gone" {
    run harness check --help
    [[ "$status" -eq 0 && "$output" == *"harness check [--fast] [--list]"* ]] || { echo "$output"; return 1; }
    for command in mode loop; do
        run harness "$command"
        [[ "$status" -ne 0 && "$output" == *"unknown command: $command"* ]] || { echo "$output"; return 1; }
    done
}

@test "install removes every retired hook from an existing setup, undo brings them back, and doctor flags them" {
    mkdir -p "$HOME/.claude/hooks" "$HOME/.codex/hooks"
    retired="guard-bash read-guard format-on-edit comment-guard stall-watch loop-stop quality-gate"
    for name in $retired; do
        for home in .claude .codex; do ln -s "$REPO/global/hooks/$name.sh" "$HOME/$home/hooks/$name.sh"; done
    done
    # shellcheck disable=SC2086 # one argument per name
    jq -n '{theme: "dark", hooks: {
        PreToolUse: [$ARGS.positional[] | {matcher: "Bash", hooks: [{type: "command", command: "\"$HOME/.claude/hooks/\(.).sh\""}]}],
        PostToolUse: [{matcher: "Edit", hooks: [{type: "command", command: "bash \"$HOME/.codex/hooks/format-on-edit.sh\" --new"}, {type: "command", command: "mine"}]}]}}' \
        --args $retired > "$HOME/.claude/settings.json"
    cp "$HOME/.claude/settings.json" "$HOME/.codex/hooks.json"
    run harness doctor
    for name in $retired; do
        [[ "$status" -ne 0 && "$output" == *"settings.json still runs $name.sh"* && "$output" == *"hooks.json still runs $name.sh"* ]] || { echo "$output"; return 1; }
    done

    run harness install --dry-run
    [[ "$output" == *"would remove the retired harness hooks from ~/.codex/hooks.json"* ]] || { echo "$output"; return 1; }
    ! grep -q 'would link .*/hooks/' <<<"$output" || return 1
    run harness install
    [[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
    for file in "$HOME/.claude/settings.json" "$HOME/.codex/hooks.json"; do
        jq -e '.theme == "dark" and .hooks == {PostToolUse: [{matcher: "Edit", hooks: [{type: "command", command: "mine"}]}]}' "$file" >/dev/null || { cat "$file"; return 1; }
    done
    [[ -z "$(ls "$HOME/.claude/hooks" "$HOME/.codex/hooks" | grep '\.sh')" ]] || return 1
    run harness doctor
    [[ "$output" == *"no retired harness hooks"* && "$output" != *"still runs"* ]] || { echo "$output"; return 1; }

    harness undo --yes
    grep -q 'guard-bash.sh' "$HOME/.claude/settings.json" && grep -q 'guard-bash.sh' "$HOME/.codex/hooks.json" || return 1
}

@test "the versioned settings wire no hooks and protect secrets" {
    run jq -e '(has("hooks") | not)
        and (.statusLine.command | contains(".claude/statusline.sh"))
        and (.permissions.deny | contains(["Read(**/.env)", "Read(**/.env.keys)", "Read(**/.env.vault)", "Read(**/.env.me)", "Read(**/.env.prod)", "Read(**/.env.docker)", "Read(**/.env.backup)"]))
        and (.permissions.deny | contains(["Read(//**/*.p8)", "Read(//**/*.p12)", "Read(//**/*.pfx)", "Read(//**/*.pem)", "Read(//**/*.key)", "Read(//**/*.jks)", "Read(//**/*.keystore)"]))
        and (.permissions.deny | map(select(contains("example"))) | length == 0)' "$PROJECT_DIR/global/claude/settings.json"
    [[ "$status" -eq 0 ]] || return 1
    [[ -x "$PROJECT_DIR/global/claude/statusline.sh" && ! -e "$PROJECT_DIR/global/hooks" && ! -e "$PROJECT_DIR/global/codex/hooks.json" ]] || return 1
}

@test "status line shows model, directory, branch, context, and cost" {
    git -C "$REPO" init -q -b feature/demo
    run bash -c "jq -n --arg d '$REPO' '{model: {display_name: \"Opus\"}, workspace: {current_dir: \$d}, context_window: {used_percentage: 42.4}, cost: {total_cost_usd: 1.234}}' | '$PROJECT_DIR/global/claude/statusline.sh'"
    [[ "$status" -eq 0 ]] || return 1
    [[ "$output" == "Opus · $(basename "$REPO") · feature/demo* · ctx 42% · \$1.23" ]] || { echo "$output"; return 1; }
}

@test "status line leaves out what the session doesn't know yet, and keeps every value in its place" {
    line() { "$PROJECT_DIR/global/claude/statusline.sh" <<<"$1"; }
    [[ "$(line '{"model": {"display_name": "Opus"}, "workspace": {"current_dir": "/none/app"}, "cost": {"total_cost_usd": 0.5}}')" == "Opus · app · \$0.50" ]] || return 1
    [[ "$(line '{"model": {"display_name": "Opus"}, "workspace": {"current_dir": "/none/my app"}, "context_window": {"used_percentage": 12}}')" == "Opus · my app · ctx 12%" ]] || return 1
    [[ "$(line '{"cost": {"total_cost_usd": 0.5}}')" == "? ·  · \$0.50" ]] || return 1
}

@test "hold lists the folders in ~/BN first, and only --apply writes their local ask rules" {
    run harness hold
    [[ "$status" -eq 0 && "$output" == *"no ~/BN on this machine"* ]] || { echo "$output"; return 1; }
    mkdir -p "$HOME/BN/group/app/node_modules/dep/.git" "$HOME/BN/web/.claude"
    git -C "$HOME/BN/group/app" init -q
    git -C "$HOME/BN/web" init -q
    echo '{"permissions": {"allow": ["Bash(ls)"], "ask": ["Bash(rm *)"]}}' > "$HOME/BN/web/.claude/settings.local.json"
    before=$(snapshot "$HOME/BN")

    for flags in "" "--apply --dry-run"; do
        # shellcheck disable=SC2086 # separate flags
        run harness hold $flags
        [[ "$status" -eq 0 && "$output" == *"○ ~/BN: no ask rules yet"* && "$output" == *"○ ~/BN/group: no"* && "$output" == *"○ ~/BN/group/app: no"* && "$output" == *"○ ~/BN/web: no"* && "$output" == *"4 of 4 have no ask rules"* ]] || { echo "$output"; return 1; }
        [[ "$(snapshot "$HOME/BN")" == "$before" ]] || return 1
    done
    harness install
    run harness doctor
    [[ "$status" -ne 0 && "$output" == *"4 folder(s) in ~/BN have no ask rules"* ]] || { echo "$output"; return 1; }

    run harness hold --apply
    [[ "$status" -eq 0 && "$output" == *"4 of 4 ask first"* ]] || { echo "$output"; return 1; }
    for dir in "$HOME/BN" "$HOME/BN/group" "$HOME/BN/group/app" "$HOME/BN/web"; do
        jq -e '.permissions.ask | index("Bash(git commit *)") != null and index("Bash(git push *)") != null and index("Bash(gh pr create *)") != null' "$dir/.claude/settings.local.json" >/dev/null || return 1
    done
    jq -e '.permissions.allow == ["Bash(ls)"] and (.permissions.ask | index("Bash(rm *)") != null)' "$HOME/BN/web/.claude/settings.local.json" >/dev/null || return 1
    [[ -z "$(git -C "$HOME/BN/web" status --porcelain)" && -z "$(git -C "$HOME/BN/group/app" status --porcelain)" ]] || return 1
    before=$(snapshot "$HOME/BN")
    run harness hold --apply
    [[ "$status" -eq 0 && "$(snapshot "$HOME/BN")" == "$before" ]] || return 1
    run harness doctor
    [[ "$output" != *"no ask rules"* ]] || { echo "$output"; return 1; }
}

@test "hold never edits a versioned local settings file, and --apply belongs to hold" {
    mkdir -p "$HOME/BN/app/.claude"
    git -C "$HOME/BN/app" init -q
    echo '{}' > "$HOME/BN/app/.claude/settings.local.json"
    git -C "$HOME/BN/app" add -f .claude/settings.local.json
    run harness hold --apply
    [[ "$status" -ne 0 && "$output" == *"is versioned there; left unchanged"* && "$(cat "$HOME/BN/app/.claude/settings.local.json")" == '{}' ]] || { echo "$output"; return 1; }
    run harness install --apply
    [[ "$status" -ne 0 && "$output" == *"--apply only goes with hold"* ]] || return 1
}

@test "the versioned settings let a verified PR through, ask before main and merges, and turn off two skills" {
    jq -e '(.permissions.allow | index("Bash(git commit *)") != null and index("Bash(git push -u origin feature/*)") != null and index("Bash(gh pr create *)") != null)
        and (.permissions.ask | index("Bash(gh pr merge *)") != null and index("Bash(gh api */merge*)") != null and index("Bash(gh api *mergePullRequest*)") != null and index("Bash(git push * main)") != null and index("Bash(git push *:main *)") != null and index("Bash(git push *refs/heads/main)") != null)
        and (.permissions.deny | index("Bash(git push * --force*)") != null)
        and .skillOverrides == {"impeccable": "off", "mobile-app-design": "off"}' "$PROJECT_DIR/global/claude/settings.json" >/dev/null || return 1
}

@test "the global instructions stay short and hold no rule against the delivery flow" {
    [[ "$(wc -w < "$PROJECT_DIR/global/AGENTS.md")" -lt 417 ]] || return 1
    ! grep -rniE 'only when the (user|request) asks for (it|a pr)|without a request for prs|asking for (a )?prs? .*approves' "$PROJECT_DIR/global/AGENTS.md" "$PROJECT_DIR/skills" || return 1
}

@test "hold reaches linked folders, deep repositories, and the folders that lead to them" {
    mkdir -p "$TEST_TMP/disk/a b/c/d/e/f/deep" "$TEST_TMP/elsewhere/linked" "$TEST_TMP/elsewhere/group/inner"
    ln -s "$TEST_TMP/disk" "$HOME/BN"
    ln -s "$TEST_TMP/elsewhere/linked" "$HOME/BN/linked"
    ln -s "$TEST_TMP/elsewhere/group" "$HOME/BN/group"
    for dir in "a b/c/d/e/f/deep" linked group/inner; do git -C "$HOME/BN/$dir" init -q; done
    run harness hold --apply
    [[ "$status" -eq 0 && "$output" == *"10 of 10 ask first"* ]] || { echo "$output"; return 1; }
    for dir in . "a b" "a b/c/d/e/f" "a b/c/d/e/f/deep" linked group group/inner; do
        [[ -f "$HOME/BN/$dir/.claude/settings.local.json" ]] || { echo "$dir"; return 1; }
    done
}

@test "hold --remove takes out only its rules, and undo still restores the last install" {
    mkdir -p "$HOME/BN/app/.claude" "$HOME/BN/web" "$HOME/.claude"
    git -C "$HOME/BN/app" init -q
    git -C "$HOME/BN/web" init -q
    echo '{"permissions": {"ask": ["Bash(rm *)"]}}' > "$HOME/BN/app/.claude/settings.local.json"
    echo '{"model": "opus"}' > "$HOME/.claude/settings.json"
    harness install
    harness hold --apply
    run harness undo --dry-run
    [[ "$output" == *"~/.claude/settings.json"* && "$output" != *BN* ]] || { echo "$output"; return 1; }
    run harness hold --remove
    [[ "$status" -eq 0 && "$output" == *"~/BN/app: ask rules removed"* ]] || { echo "$output"; return 1; }
    jq -e '. == {"permissions": {"ask": ["Bash(rm *)"]}}' "$HOME/BN/app/.claude/settings.local.json" >/dev/null || return 1
    [[ ! -e "$HOME/BN/web/.claude/settings.local.json" && ! -e "$HOME/BN/.claude/settings.local.json" ]] || return 1
}

@test "hold leaves an unreadable settings file alone and says so" {
    mkdir -p "$HOME/BN/app/.claude"
    git -C "$HOME/BN/app" init -q
    echo '{ // note' > "$HOME/BN/app/.claude/settings.local.json"
    run harness hold --apply
    [[ "$status" -ne 0 && "$output" == *"is not a valid JSON object; left unchanged"* && "$(cat "$HOME/BN/app/.claude/settings.local.json")" == '{ // note' ]] || { echo "$output"; return 1; }
}
