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

scan() {
    printf '%s\n' "$@" | "$PROJECT_DIR/tests/evals/comment-scan.sh"
}

@test "comment scan flags the comments a change adds, trailing ones included" {
    for line in \
        '/app/src/Card.tsx|// compute the total' \
        '/app/src/Card.tsx|const a = 1; // one' \
        '/app/src/Card.tsx|{/* header */}' \
        '/app/User.php|# legacy hack' \
        '/app/User.php|$x = 1; # why' \
        '/app/svc.py|x = 2  # bump' \
        '/app/a.css|/* reset */' \
        '/app/a.ts|x = y; /* why */'; do
        run scan "${line%%|*}"$'\t+'"${line#*|}"
        [[ -n "$output" ]] || { echo "missed: $line"; return 1; }
    done
}

@test "comment scan ignores code, shebangs, docblock tags, links, moved comments, and generated or non-code files" {
    for line in \
        '/app/main.go|*p = 5' \
        '/app/bin.php|#!/usr/bin/env php' \
        '/app/svc.py|print("a # b")' \
        '/app/a.ts|// eslint-disable-next-line no-console' \
        '/app/a.ts|// @ts-expect-error vendor types' \
        '/app/a.ts|// https://github.com/org/repo/issues/1' \
        '/app/A.php| * @param array<int, User> $users' \
        '/app/A.php|#[Override]' \
        '/app/a.css|* { margin: 0 }' \
        '/app/README.md|# Title' \
        '/app/vendor/pkg/a.php|// vendored' \
        '/app/src/vite-env.d.ts|// generated' \
        '/app/components/ui/button.tsx|// generated' \
        '/app/public/app.min.js|// generated' \
        '/app/.expo/types/router.ts|// generated'; do
        run scan "${line%%|*}"$'\t+'"${line#*|}"
        [[ "$status" -eq 0 && -z "$output" ]] || { echo "wrongly flagged: $line -> $output"; return 1; }
    done
    run scan $'/app/a.ts\t-// keep' $'/app/a.ts\t+let b = 2' $'/app/a.ts\t+// keep'
    [[ -z "$output" ]] || { echo "flagged a moved comment: $output"; return 1; }
}

@test "comment scan reads lines indented and aligned with tabs" {
    run bash -c "printf 'main.go\t+\t// tab comment\nmain.go\t+\tx := f()\t// trailing\n' | '$PROJECT_DIR/tests/evals/comment-scan.sh'"
    [[ "$output" == *"main.go: // tab comment"* && "$output" == *"// trailing"* ]] || { echo "$output"; return 1; }
}

@test "comment scan allows directives that change how code builds or lints" {
    for line in \
        'vite-env.ts|/// <reference types="vite/client" />' \
        'main.go|//go:embed static' \
        'main.go|//go:build linux' \
        'main.go|//go:generate stringer -type=Kind' \
        'main.go|// +build linux' \
        'main.go|x := f() //nolint:errcheck' \
        'View.swift|// MARK: - Body' \
        'Package.swift|// swift-tools-version: 6.4' \
        'Package.swift|// swift-tools-version:5.9' \
        'View.swift|// swiftlint:disable force_cast' \
        'a.ts|// #region filters' \
        'A.php|#endregion' \
        'app.rb|# frozen_string_literal: true' \
        'svc.py|x = 1  # pragma: no cover'; do
        run bash -c "printf '%s\t+%s\n' '${line%%|*}' '${line#*|}' | '$PROJECT_DIR/tests/evals/comment-scan.sh'"
        [[ -z "$output" ]] || { echo "wrongly flagged: $line -> $output"; return 1; }
    done
}

@test "comment scan allows rustdoc in the crates of a Rust workspace, and nothing else" {
    for line in \
        'crates/sentry/src/lib.rs|//! Reports errors to Sentry.' \
        '/repo/crates/sentry/src/client.rs|    /// use sentry_laravel_rust::Sentry;'; do
        run bash -c "printf '%s\t+%s\n' '${line%%|*}' '${line#*|}' | '$PROJECT_DIR/tests/evals/comment-scan.sh'"
        [[ -z "$output" ]] || { echo "wrongly flagged: $line -> $output"; return 1; }
    done
    for line in \
        'crates/sentry/src/lib.rs|// explains the next line' \
        'src/main.rs|/// a doc comment outside crates/' \
        'crates/app/src/view.ts|/// a triple slash in TypeScript'; do
        run bash -c "printf '%s\t+%s\n' '${line%%|*}' '${line#*|}' | '$PROJECT_DIR/tests/evals/comment-scan.sh'"
        [[ -n "$output" ]] || { echo "not flagged: $line"; return 1; }
    done
}
