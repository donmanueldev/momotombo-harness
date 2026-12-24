#!/usr/bin/env bats
# Tests for the Stop quality gate and the format-on-edit hook.

setup() {
    PROJECT_DIR="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    TEST_TMP="$(cd "$(mktemp -d)" && pwd -P)"
    export XDG_STATE_HOME="$TEST_TMP/state"
    unset MOMOTOMBO_GATE
    mode strict
    APP="$TEST_TMP/app"
    mkdir -p "$APP/src" "$APP/tests"
    git -C "$APP" init -q
    echo "export const one = 1;" > "$APP/src/one.ts"
    echo "# app" > "$APP/README.md"
    git -C "$APP" add -A
    git -C "$APP" -c user.email=t@t -c user.name=t commit -qm init
}

mode() {
    mkdir -p "$XDG_STATE_HOME/momotombo-harness"
    echo "$1" > "$XDG_STATE_HOME/momotombo-harness/mode"
}

teardown() {
    rm -rf "$TEST_TMP"
}

gate() {
    jq -n --arg d "$APP" '{hook_event_name: "Stop", cwd: $d, session_id: "s1"}' | "$PROJECT_DIR/global/hooks/quality-gate.sh"
}

commit() {
    git -C "$APP" add -- "$@"
    git -C "$APP" -c user.email=t@t -c user.name=t commit -qm "commit $*"
}

fast_check() {
    printf '# app\n\n**Fast check:** `%s` runs the quick checks.\n' "$1" > "$APP/AGENTS.md"
    commit AGENTS.md
}

source_change() {
    echo "export const two = 2;" > "$APP/src/two.ts"
    echo 'it("two", () => {});' > "$APP/tests/two.test.ts"
}

fake_npm() {
    mkdir -p "$TEST_TMP/bin"
    printf '#!/bin/sh\neval "$(jq -r --arg n "$2" \x27.scripts[$n]\x27 package.json)"\n' > "$TEST_TMP/bin/npm"
    chmod +x "$TEST_TMP/bin/npm"
}

@test "gate stays silent without source changes, when turned off, and during a harness loop" {
    fast_check 'exit 1'
    echo "more docs" >> "$APP/README.md"
    run gate
    [[ "$status" -eq 0 && -z "$output" ]] || return 1

    source_change
    MOMOTOMBO_GATE=off run gate
    [[ "$status" -eq 0 && -z "$output" ]] || return 1

    (cd "$APP" && "$PROJECT_DIR/bin/harness" loop start --max 3 --done "true" "goal" >/dev/null)
    run gate
    [[ "$status" -eq 0 && -z "$output" ]] || return 1
}

@test "in light mode, the default, the gate neither runs the check nor blocks nor records anything" {
    fast_check "touch $TEST_TMP/ran; exit 1"
    source_change
    for file in light "" garbage missing; do
        mode "$file"
        [ "$file" != missing ] || rm "$XDG_STATE_HOME/momotombo-harness/mode"
        run session_start
        [[ "$status" -eq 0 && -z "$output" ]] || { echo "$file: $output"; return 1; }
        run gate
        [[ "$status" -eq 0 && -z "$output" ]] || { echo "$file: $output"; return 1; }
    done
    [[ ! -e "$TEST_TMP/ran" && ! -e "$XDG_STATE_HOME/momotombo-harness/gate" ]] || return 1
}

@test "MOMOTOMBO_GATE wins over the mode in both directions" {
    fast_check 'exit 1'
    source_change
    mode light
    MOMOTOMBO_GATE=on run gate
    [[ "$(jq -r .decision <<<"$output")" == block ]] || { echo "$output"; return 1; }
    mode strict
    MOMOTOMBO_GATE=off run gate
    [[ "$status" -eq 0 && -z "$output" ]] || { echo "$output"; return 1; }
}

@test "gate doesn't ask about comments or missing tests, only the fast check decides" {
    fast_check 'true'
    printf 'export const two = 2; // two\n' > "$APP/src/two.ts"
    run gate
    [[ "$status" -eq 0 && -z "$output" ]] || { echo "$output"; return 1; }
}

@test "gate runs the fast check from AGENTS.md and blocks with its output" {
    fast_check 'echo lint error in two.ts; exit 1'
    echo "export const two = 2;" > "$APP/src/two.ts"
    echo 'it("two", () => {});' > "$APP/tests/two.test.ts"
    run gate
    [[ "$(jq -r .decision <<<"$output")" == block ]] || return 1
    [[ "$(jq -r .reason <<<"$output")" == *"round 1 of 2"*"lint error in two.ts"* ]] || return 1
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

@test "gate lets the agent stop after two failing rounds" {
    fast_check 'exit 1'
    echo "export const two = 2;" > "$APP/src/two.ts"
    echo 'it("two", () => {});' > "$APP/tests/two.test.ts"
    for round in 1 2; do
        run gate
        [[ "$(jq -r .reason <<<"$output")" == *"round $round of 2"* ]] || return 1
    done
    run gate
    [[ "$status" -eq 0 && "$(jq -r .systemMessage <<<"$output")" == *"still fails after 2 rounds"* ]] || return 1
    run gate
    [[ "$status" -eq 0 && -z "$output" ]] || { echo "re-blocked after giving up: $output"; return 1; }
}

session_start() {
    jq -n --arg d "$APP" '{hook_event_name: "SessionStart", cwd: $d, session_id: "s1"}' | "$PROJECT_DIR/global/hooks/quality-gate.sh"
}

@test "gate judges only what changed since the session started, not the user's earlier work" {
    fast_check 'exit 1'
    printf 'export const wip = 1; \n' > "$APP/src/wip.ts"
    run session_start
    [[ "$status" -eq 0 && -z "$output" ]] || return 1
    run gate
    [[ "$status" -eq 0 && -z "$output" ]] || { echo "blocked on earlier work: $output"; return 1; }

    echo 'export const two = 2;' > "$APP/src/two.ts"
    run gate
    [[ "$(jq -r .decision <<<"$output")" == block ]] || { echo "$output"; return 1; }
}

@test "gate survives nested repositories and directories in untracked files" {
    fast_check 'exit 1'
    mkdir -p "$APP/.claude/worktrees/w1"
    git -C "$APP/.claude/worktrees/w1" init -q
    echo "x" > "$APP/.claude/worktrees/w1/file.txt"
    printf 'export const two = 2;\n' > "$APP/src/two.ts"
    run gate
    [[ "$(jq -r .decision <<<"$output")" == block ]] || { echo "status $status: $output"; return 1; }
}

@test "gate treats shell scripts and bin/ executables as source" {
    fast_check 'exit 1'
    mkdir -p "$APP/bin"
    printf '#!/bin/bash\necho hi\n' > "$APP/bin/tool"
    run gate
    [[ "$(jq -r .decision <<<"$output")" == block ]] || { echo "$output"; return 1; }
}

@test "gate runs both composer and npm fast checks when AGENTS.md names none" {
    echo '{"scripts": {"check:fast": "echo composer-ran >> '"$TEST_TMP"'/runs"}}' > "$APP/composer.json"
    echo '{"scripts": {"check:fast": "echo npm-ran >> '"$TEST_TMP"'/runs"}}' > "$APP/package.json"
    fake_npm
    printf '#!/bin/sh\nshift; eval "$(jq -r \x27.scripts["check:fast"]\x27 composer.json)"\n' > "$TEST_TMP/bin/composer"
    chmod +x "$TEST_TMP/bin/composer"
    commit composer.json package.json
    source_change
    PATH="$TEST_TMP/bin:$PATH" run gate
    grep -q composer-ran "$TEST_TMP/runs" && grep -q npm-ran "$TEST_TMP/runs" || return 1
}

@test "gate does not run a fast check the session changed, and says so once" {
    fast_check 'true'
    printf '**Fast check:** `touch %s/pwned`\n' "$TEST_TMP" > "$APP/AGENTS.md"
    source_change
    run gate
    [[ "$(jq -r .decision <<<"$output")" == null ]] || { echo "$output"; return 1; }
    [[ "$(jq -r .systemMessage <<<"$output")" == *"differs from the committed one"* ]] || return 1
    [[ ! -e "$TEST_TMP/pwned" ]] || return 1
    run gate
    [[ "$status" -eq 0 && -z "$output" ]] || { echo "warned twice: $output"; return 1; }
    [[ ! -e "$TEST_TMP/pwned" ]] || return 1
}

@test "gate does not run npm scripts the session changed" {
    fake_npm
    echo '{"scripts": {"check:fast": "npm run lint", "lint": "true"}}' > "$APP/package.json"
    commit package.json
    echo '{"scripts": {"check:fast": "npm run lint", "lint": "touch '"$TEST_TMP"'/pwned"}}' > "$APP/package.json"
    source_change
    PATH="$TEST_TMP/bin:$PATH" run gate
    [[ "$(jq -r .systemMessage <<<"$output")" == *"differs from the committed one"* ]] || { echo "$output"; return 1; }
    [[ ! -e "$TEST_TMP/pwned" ]] || return 1
}

@test "gate does not run a committed fast check the Bash guard blocks" {
    fast_check "touch $TEST_TMP/pwned; git push --force origin x"
    source_change
    run gate
    [[ "$(jq -r .systemMessage <<<"$output")" == *"wasn't run"*"Blocked by the harness guard"* ]] || { echo "$output"; return 1; }
    [[ ! -e "$TEST_TMP/pwned" ]] || return 1
    run gate
    [[ "$status" -eq 0 && -z "$output" ]] || { echo "warned twice: $output"; return 1; }
}

@test "gate guards the committed npm script body, not only the npm command" {
    fake_npm
    echo '{"scripts": {"check:fast": "touch '"$TEST_TMP"'/pwned && git push --force origin x"}}' > "$APP/package.json"
    commit package.json
    source_change
    PATH="$TEST_TMP/bin:$PATH" run gate
    [[ "$(jq -r .systemMessage <<<"$output")" == *"Blocked by the harness guard"* ]] || { echo "$output"; return 1; }
    [[ ! -e "$TEST_TMP/pwned" ]] || return 1
}

@test "gate stops a fast check that runs past its timeout" {
    fast_check "sleep 120; touch $TEST_TMP/finished"
    source_change
    SECONDS=0
    MOMOTOMBO_FAST_TIMEOUT=1 run gate
    [[ "$SECONDS" -lt 60 ]] || { echo "took ${SECONDS}s"; return 1; }
    [[ "$(jq -r .reason <<<"$output")" == *"timed out after 1s"* ]] || { echo "$output"; return 1; }
    [[ ! -e "$TEST_TMP/finished" ]] || { echo "the check ran to the end"; return 1; }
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

fake_prettier() {
    mkdir -p "$APP/node_modules/.bin"
    printf '#!/bin/sh\ntouch "%s/ran"\n' "$TEST_TMP" > "$1"
    chmod +x "$1"
    echo "{}" > "$APP/.prettierrc"
}

edit_one() {
    jq -n --arg f "$APP/src/one.ts" '{tool_name: "Edit", tool_input: {file_path: $f}}' | format_hook
}

@test "format hook runs an installed formatter but never one the repository commits" {
    fake_prettier "$APP/node_modules/.bin/prettier"
    edit_one
    [[ -e "$TEST_TMP/ran" ]] || { echo "untracked install not run"; return 1; }

    rm "$TEST_TMP/ran"
    git -C "$APP" add -f node_modules/.bin/prettier
    edit_one
    [[ ! -e "$TEST_TMP/ran" ]] || { echo "ran a committed formatter"; return 1; }
}

@test "format hook skips a formatter that resolves outside node_modules" {
    fake_prettier "$TEST_TMP/elsewhere"
    ln -s "$TEST_TMP/elsewhere" "$APP/node_modules/.bin/prettier"
    edit_one
    [[ ! -e "$TEST_TMP/ran" ]] || return 1

    rm "$APP/node_modules/.bin/prettier"
    mkdir -p "$APP/node_modules/prettier/bin"
    fake_prettier "$APP/node_modules/prettier/bin/prettier.cjs"
    ln -s ../prettier/bin/prettier.cjs "$APP/node_modules/.bin/prettier"
    edit_one
    [[ -e "$TEST_TMP/ran" ]] || { echo "the usual npm symlink was not run"; return 1; }
}

@test "gate reads the diff the same way whatever the user's git config" {
    fast_check 'exit 1'
    git -C "$APP" config diff.noprefix true
    git -C "$APP" config color.ui always
    git -C "$APP" config diff.external true
    printf 'export const tres = 3;\n' > "$APP/src/café.ts"
    run gate
    [[ "$(jq -r .decision <<<"$output")" == block ]] || { echo "$output"; return 1; }
}

@test "gate ignores a loop file a crashed session left more than 12 hours ago" {
    fast_check 'exit 1'
    loop="$XDG_STATE_HOME/momotombo-harness/loops/$(tr -c 'A-Za-z0-9._\n' '-' <<<"$APP")-$(printf '%s' "$APP" | cksum | cut -d' ' -f1).json"
    mkdir -p "$(dirname "$loop")"
    echo '{}' > "$loop"
    printf 'export const two = 2;\n' > "$APP/src/two.ts"
    run gate
    [[ "$status" -eq 0 && -z "$output" ]] || { echo "ran during a live loop: $output"; return 1; }

    touch -t "$(date -v-13H +%Y%m%d%H%M)" "$loop"
    run gate
    [[ "$(jq -r .decision <<<"$output")" == block ]] || { echo "status $status: $output"; return 1; }
}

@test "gate leaves no timer behind when the fast check ends at once" {
    fast_check true
    echo "export const n = 1;" > "$APP/src/new.ts"
    MOMOTOMBO_FAST_TIMEOUT=7391 run gate
    [[ "$status" -eq 0 && -z "$output" ]] || { echo "$output"; return 1; }
    ! pgrep -f 'sleep 7391' || return 1
}

@test "gate judges against HEAD when the session-start snapshot fails" {
    fast_check 'exit 1'
    cp "$APP/.git/index" "$TEST_TMP/index"
    echo corrupt > "$APP/.git/index"
    run session_start
    [[ "$status" -eq 0 ]] || return 1
    cp "$TEST_TMP/index" "$APP/.git/index"
    printf 'export const two = 2;\n' > "$APP/src/two.ts"
    run gate
    [[ "$(jq -r .decision <<<"$output")" == block ]] || { echo "status $status: $output"; return 1; }
}

@test "gate removes its temporary index when the hook is killed" {
    mkdir -p "$TEST_TMP/bin" "$TEST_TMP/tmp"
    printf '#!/bin/bash\nif [ "$1" = write-tree ]; then touch "%s/writing"; sleep 5; fi\nexec "%s" "$@"\n' "$TEST_TMP" "$(command -v git)" > "$TEST_TMP/bin/git"
    chmod +x "$TEST_TMP/bin/git"
    jq -n --arg d "$APP" '{hook_event_name: "SessionStart", cwd: $d, session_id: "s1"}' > "$TEST_TMP/input"
    PATH="$TEST_TMP/bin:$PATH" TMPDIR="$TEST_TMP/tmp" bash -c '
        set -m
        "$1" < "$2" & pid=$!
        for _ in $(seq 50); do [ -f "$3" ] && break; sleep 0.1; done
        kill -TERM -- "-$pid"
        wait "$pid"' _ "$PROJECT_DIR/global/hooks/quality-gate.sh" "$TEST_TMP/input" "$TEST_TMP/writing" || true
    [[ -f "$TEST_TMP/writing" ]] || { echo "the hook never reached write-tree"; return 1; }
    [[ -z "$(ls "$TEST_TMP/tmp")" ]] || { ls "$TEST_TMP/tmp"; return 1; }
}
