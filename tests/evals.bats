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
