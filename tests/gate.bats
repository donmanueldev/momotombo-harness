#!/usr/bin/env bats
# Tests for the Stop quality gate and the format-on-edit hook.

setup() {
    PROJECT_DIR="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    TEST_TMP="$(cd "$(mktemp -d)" && pwd -P)"
    export XDG_STATE_HOME="$TEST_TMP/state"
    unset MOMOTOMBO_GATE
    APP="$TEST_TMP/app"
    mkdir -p "$APP/src" "$APP/tests"
    git -C "$APP" init -q
    echo "export const one = 1;" > "$APP/src/one.ts"
    echo "# app" > "$APP/README.md"
    git -C "$APP" add -A
    git -C "$APP" -c user.email=t@t -c user.name=t commit -qm init
}

teardown() {
    rm -rf "$TEST_TMP"
}

gate() {
    jq -n --arg d "$APP" '{hook_event_name: "Stop", cwd: $d, session_id: "s1"}' | "$PROJECT_DIR/global/hooks/quality-gate.sh"
}

fast_check() {
    printf '# app\n\n**Fast check:** `%s` runs the quick checks.\n' "$1" > "$APP/AGENTS.md"
}

@test "gate stays silent without source changes, when turned off, and during a harness loop" {
    echo "more docs" >> "$APP/README.md"
    run gate
    [[ "$status" -eq 0 && -z "$output" ]] || return 1

    echo "// why" >> "$APP/src/one.ts"
    MOMOTOMBO_GATE=off run gate
    [[ "$status" -eq 0 && -z "$output" ]] || return 1

    (cd "$APP" && "$PROJECT_DIR/bin/harness" loop start --max 3 --done "true" "goal" >/dev/null)
    run gate
    [[ "$status" -eq 0 && -z "$output" ]] || return 1
}

@test "gate catches comments in files written outside the edit tools" {
    printf 'export const two = 2; // two\n' > "$APP/src/two.ts"
    printf 'it("adds", () => {});\n' > "$APP/tests/two.test.ts"
    run gate
    [[ "$(jq -r .decision <<<"$output")" == block ]] || return 1
    [[ "$(jq -r .reason <<<"$output")" == *"src/two.ts:"*"// two"* ]] || return 1
}

@test "gate ignores comments that were already committed" {
    printf '// license header\nexport const one = 1;\n' > "$APP/src/one.ts"
    git -C "$APP" -c user.email=t@t -c user.name=t commit -qam header
    printf '// license header\nexport const one = 2;\n' > "$APP/src/one.ts"
    printf 'it("one", () => {});\n' > "$APP/tests/one.test.ts"
    run gate
    [[ "$status" -eq 0 && -z "$output" ]] || return 1
}

@test "gate asks once for a test when only source files changed" {
    echo "export const two = 2;" > "$APP/src/two.ts"
    run gate
    [[ "$(jq -r .reason <<<"$output")" == *"no test file did"* ]] || return 1
    run gate
    [[ "$status" -eq 0 && -z "$output" ]] || return 1
}

@test "gate runs the fast check from AGENTS.md and blocks with its output" {
    fast_check 'echo lint error in two.ts; exit 1'
    echo "export const two = 2;" > "$APP/src/two.ts"
    echo 'it("two", () => {});' > "$APP/tests/two.test.ts"
    run gate
    [[ "$(jq -r .decision <<<"$output")" == block ]] || return 1
    [[ "$(jq -r .reason <<<"$output")" == *"round 1 of 5"*"lint error in two.ts"* ]] || return 1
}

@test "gate passes a green diff once and does not rerun the check for the same diff" {
    fast_check "echo run >> $TEST_TMP/runs"
    echo "export const two = 2;" > "$APP/src/two.ts"
    echo 'it("two", () => {});' > "$APP/tests/two.test.ts"
    run gate
    [[ "$status" -eq 0 && -z "$output" ]] || return 1
    run gate
    [[ "$(wc -l < "$TEST_TMP/runs" | tr -d ' ')" == 1 ]] || return 1
    echo "export const three = 3;" >> "$APP/src/two.ts"
    run gate
    [[ "$(wc -l < "$TEST_TMP/runs" | tr -d ' ')" == 2 ]] || return 1
}

@test "gate lets the agent stop after five failing rounds" {
    fast_check 'exit 1'
    echo "export const two = 2;" > "$APP/src/two.ts"
    echo 'it("two", () => {});' > "$APP/tests/two.test.ts"
    for round in 1 2 3 4 5; do
        run gate
        [[ "$(jq -r .reason <<<"$output")" == *"round $round of 5"* ]] || return 1
    done
    run gate
    [[ "$status" -eq 0 && "$(jq -r .systemMessage <<<"$output")" == *"still fails after 5 rounds"* ]] || return 1
    run gate
    [[ "$status" -eq 0 && -z "$output" ]] || { echo "re-blocked after giving up: $output"; return 1; }
}

session_start() {
    jq -n --arg d "$APP" '{hook_event_name: "SessionStart", cwd: $d, session_id: "s1"}' | "$PROJECT_DIR/global/hooks/quality-gate.sh"
}

@test "gate judges only what changed since the session started, not the user's earlier work" {
    fast_check 'exit 1'
    printf 'export const wip = 1; // user wip\n' > "$APP/src/wip.ts"
    run session_start
    [[ "$status" -eq 0 && -z "$output" ]] || return 1
    run gate
    [[ "$status" -eq 0 && -z "$output" ]] || { echo "blocked on earlier work: $output"; return 1; }

    printf 'export const two = 2; // agent\n' > "$APP/src/two.ts"
    run gate
    [[ "$(jq -r .reason <<<"$output")" == *"src/two.ts:"*"// agent"* ]] || return 1
    [[ "$(jq -r .reason <<<"$output")" != *"user wip"* ]] || return 1
}

@test "gate survives nested repositories and directories in untracked files" {
    mkdir -p "$APP/.claude/worktrees/w1"
    git -C "$APP/.claude/worktrees/w1" init -q
    echo "x" > "$APP/.claude/worktrees/w1/file.txt"
    printf 'export const two = 2; // two\n' > "$APP/src/two.ts"
    run gate
    [[ "$(jq -r .decision <<<"$output")" == block ]] || { echo "status $status: $output"; return 1; }
}

@test "gate treats shell scripts and bin/ executables as source" {
    mkdir -p "$APP/bin"
    printf '#!/bin/bash\necho hi\n' > "$APP/bin/tool"
    run gate
    [[ "$(jq -r .reason <<<"$output")" == *"no test file did"* ]] || { echo "$output"; return 1; }
}

@test "gate runs both composer and npm fast checks when AGENTS.md names none" {
    echo '{"scripts": {"check:fast": "echo composer-ran >> '"$TEST_TMP"'/runs"}}' > "$APP/composer.json"
    echo '{"scripts": {"check:fast": "echo npm-ran >> '"$TEST_TMP"'/runs"}}' > "$APP/package.json"
    mkdir -p "$TEST_TMP/bin"
    printf '#!/bin/sh\nshift; eval "$(jq -r \x27.scripts["check:fast"]\x27 composer.json)"\n' > "$TEST_TMP/bin/composer"
    printf '#!/bin/sh\neval "$(jq -r \x27.scripts["check:fast"]\x27 package.json)"\n' > "$TEST_TMP/bin/npm"
    chmod +x "$TEST_TMP/bin/composer" "$TEST_TMP/bin/npm"
    echo "export const two = 2;" > "$APP/src/two.ts"
    echo 'it("two", () => {});' > "$APP/tests/two.test.ts"
    PATH="$TEST_TMP/bin:$PATH" run gate
    grep -q composer-ran "$TEST_TMP/runs" && grep -q npm-ran "$TEST_TMP/runs" || return 1
}

format_hook() {
    "$PROJECT_DIR/global/hooks/format-on-edit.sh"
}

@test "format hook runs the project's own formatter on the edited file" {
    mkdir -p "$APP/node_modules/.bin" "$APP/vendor/bin"
    printf '#!/bin/sh\nfor a; do f="$a"; done\necho "prettier $f" >> "%s/calls"\n' "$TEST_TMP" > "$APP/node_modules/.bin/prettier"
    printf '#!/bin/sh\nfor a; do f="$a"; done\necho "pint $f" >> "%s/calls"\n' "$TEST_TMP" > "$APP/vendor/bin/pint"
    chmod +x "$APP/node_modules/.bin/prettier" "$APP/vendor/bin/pint"
    echo "{}" > "$APP/.prettierrc"
    touch "$APP/src/User.php"

    jq -n --arg f "$APP/src/one.ts" '{tool_name: "Edit", tool_input: {file_path: $f}}' | format_hook
    jq -n --arg d "$APP" --arg p $'*** Begin Patch\n*** Update File: src/User.php\n@@\n-a\n+b\n*** End Patch' \
        '{tool_name: "apply_patch", cwd: $d, tool_input: {command: $p}}' | format_hook

    grep -qx "prettier $APP/src/one.ts" "$TEST_TMP/calls" || return 1
    grep -qx "pint $APP/src/User.php" "$TEST_TMP/calls" || return 1
}

@test "format hook leaves files alone when Prettier is installed but the project has no Prettier config" {
    mkdir -p "$APP/node_modules/.bin"
    printf '#!/bin/sh\necho called >> "%s/calls"\n' "$TEST_TMP" > "$APP/node_modules/.bin/prettier"
    chmod +x "$APP/node_modules/.bin/prettier"
    jq -n --arg f "$APP/src/one.ts" '{tool_name: "Edit", tool_input: {file_path: $f}}' | format_hook
    [[ ! -f "$TEST_TMP/calls" ]] || return 1
}

@test "format hook does nothing without a formatter or for vendored files" {
    run bash -c "jq -n --arg f '$APP/src/one.ts' '{tool_name: \"Write\", tool_input: {file_path: \$f}}' | '$PROJECT_DIR/global/hooks/format-on-edit.sh'"
    [[ "$status" -eq 0 && -z "$output" ]] || return 1
    [[ "$(cat "$APP/src/one.ts")" == "export const one = 1;" ]] || return 1

    mkdir -p "$APP/node_modules/.bin" "$APP/node_modules/pkg"
    printf '#!/bin/sh\necho called >> "%s/calls"\n' "$TEST_TMP" > "$APP/node_modules/.bin/prettier"
    chmod +x "$APP/node_modules/.bin/prettier"
    touch "$APP/node_modules/pkg/index.js"
    jq -n --arg f "$APP/node_modules/pkg/index.js" '{tool_name: "Edit", tool_input: {file_path: $f}}' | format_hook
    [[ ! -f "$TEST_TMP/calls" ]] || return 1
}
