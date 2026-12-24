#!/usr/bin/env bats
# Tests for `harness loop` and the Stop hook that keeps the agent working until the done command passes.

setup() {
    PROJECT_DIR="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    TEST_TMP="$(cd "$(mktemp -d)" && pwd -P)"
    export XDG_STATE_HOME="$TEST_TMP/state"
    APP="$TEST_TMP/app"
    mkdir -p "$APP" && git -C "$APP" init -q
}

teardown() {
    rm -rf "$TEST_TMP"
}

loop() {
    (cd "$APP" && "$PROJECT_DIR/bin/harness" loop "$@")
}

stop_hook() {
    jq -n --arg d "$APP" '{hook_event_name: "Stop", cwd: $d}' | "$PROJECT_DIR/global/hooks/loop-stop.sh"
}

@test "without a loop the Stop hook lets the agent stop" {
    run stop_hook
    [[ "$status" -eq 0 && -z "$output" ]] || return 1
}

@test "loop start needs a bounded round count, a done command, and a goal" {
    run loop start --done "true" "goal"
    [[ "$status" -ne 0 && "$output" == *"--max must be a number from 1 to 50"* ]] || return 1
    run loop start --max 99 --done "true" "goal"
    [[ "$status" -ne 0 ]] || return 1
    run loop start --max 3 "goal"
    [[ "$status" -ne 0 && "$output" == *"--done needs the command"* ]] || return 1
    run loop start --max 3 --done "true"
    [[ "$status" -ne 0 && "$output" == *"give the goal"* ]] || return 1
}

@test "an unquoted goal is rejected instead of keeping only its last word" {
    run loop start --max 3 --done true fix the bug
    [[ "$status" -ne 0 && "$output" == *"quote the goal"* ]] || { echo "$output"; return 1; }
    run loop status
    [[ "$output" == "no loop running here" ]] || return 1
}

@test "repositories whose paths differ only in - and / have separate loops" {
    mkdir -p "$TEST_TMP/x/a-b" "$TEST_TMP/x/a/b"
    git -C "$TEST_TMP/x/a-b" init -q && git -C "$TEST_TMP/x/a/b" init -q
    APP="$TEST_TMP/x/a-b"
    loop start --max 3 --done "false" "goal"
    APP="$TEST_TMP/x/a/b"
    run loop status
    [[ "$output" == "no loop running here" ]] || { echo "$output"; return 1; }
    run stop_hook
    [[ "$status" -eq 0 && -z "$output" ]] || { echo "$output"; return 1; }
}

@test "a loop file older than 12 hours is stale: status says so and the Stop hook deletes it" {
    loop start --max 3 --done "false" "goal"
    file=$(ls "$XDG_STATE_HOME"/momotombo-harness/loops/*.json)
    touch -t 202001010000 "$file"
    run loop status
    [[ "$output" == *"stale"* ]] || { echo "$output"; return 1; }
    run stop_hook
    [[ "$status" -eq 0 && -z "$output" ]] || { echo "$output"; return 1; }
    [[ ! -e "$file" ]] || return 1
}

@test "loop start --help prints the help" {
    run loop start --help
    [[ "$status" -eq 0 && "$output" == *"harness loop start"* ]] || { echo "$output"; return 1; }
}

@test "a failing done command sends the agent back with the goal and the output, round by round" {
    loop start --max 3 --done "echo tests red; exit 1" "make the tests pass"
    run stop_hook
    [[ "$(jq -r .decision <<<"$output")" == "block" ]] || return 1
    [[ "$(jq -r .reason <<<"$output")" == *"round 1 of 3"*"make the tests pass"*"tests red"* ]] || return 1
    run loop status
    [[ "$output" == *"round 1 of 3"* ]] || return 1

    run stop_hook
    [[ "$(jq -r .reason <<<"$output")" == *"round 2 of 3"* ]] || return 1
    run stop_hook
    [[ "$status" -eq 0 && "$output" == *"Loop stopped after 3 rounds"* ]] || return 1
    run loop status
    [[ "$output" == "no loop running here" ]] || return 1
}

@test "the agent sees how long the loop has been running" {
    loop start --max 5 --done "false" "goal"
    file=$(ls "$XDG_STATE_HOME"/momotombo-harness/loops/*.json)
    jq '.started -= 300' "$file" > "$file.tmp" && mv "$file.tmp" "$file"
    run stop_hook
    [[ "$(jq -r .reason <<<"$output")" == *"round 1 of 5, 5 min since it started"* ]] || { echo "$output"; return 1; }
}

@test "a done command that fails with the same output three rounds in a row ends the loop early" {
    loop start --max 10 --done "echo same error; exit 1" "goal"
    run stop_hook
    [[ "$(jq -r .reason <<<"$output")" != *"same as last round"* ]] || { echo "$output"; return 1; }
    run stop_hook
    [[ "$(jq -r .reason <<<"$output")" == *"same as last round"*"principles/quality.md"* ]] || { echo "$output"; return 1; }
    run stop_hook
    [[ "$status" -eq 0 && "$output" == *"same output 3 rounds in a row"* ]] || { echo "$output"; return 1; }
    run loop status
    [[ "$output" == "no loop running here" ]] || return 1
}

@test "a done command whose output changes keeps the loop going" {
    loop start --max 5 --done 'n=$(cat count 2>/dev/null || echo 0); echo $((n + 1)) > count; echo "try $n"; exit 1' "goal"
    for _ in 1 2 3; do
        run stop_hook
        [[ "$(jq -r .decision <<<"$output")" == "block" ]] || { echo "$output"; return 1; }
        [[ "$(jq -r .reason <<<"$output")" != *"same as last round"* ]] || { echo "$output"; return 1; }
    done
}

@test "a passing done command ends the loop and lets the agent stop" {
    loop start --max 5 --done "test -f done.txt" "create done.txt"
    run stop_hook
    [[ "$(jq -r .decision <<<"$output")" == "block" ]] || return 1
    touch "$APP/done.txt"
    run stop_hook
    [[ "$status" -eq 0 && "$output" == *"Loop finished in round 2"* ]] || return 1
    run loop status
    [[ "$output" == "no loop running here" ]] || return 1
}

@test "a loop belongs to one repository and loop stop ends it" {
    loop start --max 5 --done "false" "goal"
    run loop start --max 5 --done "false" "again"
    [[ "$status" -ne 0 && "$output" == *"already running"* ]] || return 1
    other="$TEST_TMP/other" && mkdir -p "$other" && git -C "$other" init -q
    run bash -c "jq -n --arg d '$other' '{cwd: \$d}' | '$PROJECT_DIR/global/hooks/loop-stop.sh'"
    [[ -z "$output" ]] || return 1
    run loop stop
    [[ "$output" == *"loop stopped"* ]] || return 1
    run stop_hook
    [[ -z "$output" ]] || return 1
}
