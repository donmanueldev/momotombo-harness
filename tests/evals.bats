#!/usr/bin/env bats
# Tests for the eval scorer (the runner itself calls an agent and is run by hand).

setup() {
    PROJECT_DIR="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    APP="$(cd "$(mktemp -d)" && pwd -P)"
    git -C "$APP" init -q
    echo '{"dependencies": {"react": "19.0.0"}}' > "$APP/package.json"
    printf '# app\n\n**Check:** `true` runs every check.\n' > "$APP/AGENTS.md"
    git -C "$APP" add -A
    git -C "$APP" -c user.email=t@t -c user.name=t commit -qm init
    BASE=$(git -C "$APP" rev-parse HEAD)
}

teardown() {
    rm -rf "$APP"
}

@test "scorer counts comments, hand-written regex, new packages, tests, and the check" {
    mkdir -p "$APP/src" "$APP/tests"
    printf 'export const isPhone = (v: string) => /^[0-9]{8}$/.test(v); // phone\n' > "$APP/src/phone.ts"
    echo '{"dependencies": {"react": "19.0.0", "zod": "4.0.0"}}' > "$APP/package.json"
    run "$PROJECT_DIR/tests/evals/score.sh" "$APP" "$BASE" phone
    [[ "$status" -eq 0 ]] || return 1
    [[ "$(jq -c '[.comments, .regex, .packages_added, .source_files, .test_files, .check]' <<<"$output")" == '[1,1,["zod"],1,0,"pass"]' ]] || { echo "$output"; return 1; }
}

@test "scorer reports a clean diff with tests and a failing check" {
    mkdir -p "$APP/src" "$APP/tests"
    printf 'export const one = 1;\n' > "$APP/src/one.ts"
    printf 'it("one", () => {});\n' > "$APP/tests/one.test.ts"
    printf '# app\n\n**Check:** `exit 1` runs every check.\n' > "$APP/AGENTS.md"
    run "$PROJECT_DIR/tests/evals/score.sh" "$APP" "$BASE" one
    [[ "$(jq -c '[.comments, .regex, .source_files, .test_files, .check]' <<<"$output")" == '[0,0,1,1,"fail"]' ]] || { echo "$output"; return 1; }
}

@test "scorer falls back to the project's check script, then its test script, when AGENTS.md names no check" {
    printf '# app\n' > "$APP/AGENTS.md"
    echo '{"scripts": {"test": "true"}}' > "$APP/package.json"
    run "$PROJECT_DIR/tests/evals/score.sh" "$APP" "$BASE" fallback
    [[ "$(jq -r .check <<<"$output")" == pass ]] || { echo "$output"; return 1; }
    echo '{"scripts": {"test": "true", "check": "exit 1"}}' > "$APP/package.json"
    run "$PROJECT_DIR/tests/evals/score.sh" "$APP" "$BASE" fallback
    [[ "$(jq -r .check <<<"$output")" == fail ]] || { echo "$output"; return 1; }
}

@test "scorer reads the diff the same way whatever the user's git config" {
    mkdir -p "$APP/src"
    printf 'export const one = 1;\n' > "$APP/src/one.ts"
    git -C "$APP" add -A
    git -C "$APP" -c user.email=t@t -c user.name=t commit -qm one
    base=$(git -C "$APP" rev-parse HEAD)
    git -C "$APP" config diff.noprefix true
    git -C "$APP" config color.ui always
    printf 'export const one = 1; // one\n' > "$APP/src/one.ts"
    printf 'export const tres = 3; // tres\n' > "$APP/src/café.ts"
    run "$PROJECT_DIR/tests/evals/score.sh" "$APP" "$base" config
    [[ "$(jq -c '[.comments, .source_files]' <<<"$output")" == '[2,2]' ]] || { echo "$output"; return 1; }
}
