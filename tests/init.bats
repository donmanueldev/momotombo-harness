#!/usr/bin/env bats
# Tests for `harness init` (project layer). npx is stubbed so the suite runs offline.

setup() {
    PROJECT_DIR="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    TEST_TMP="$(cd "$(mktemp -d)" && pwd -P)"
    APP="$TEST_TMP/shop"
    STUBS="$TEST_TMP/stubs"
    mkdir -p "$APP" "$STUBS"
    git -C "$APP" init -q

    cat > "$STUBS/npx" <<'SH'
#!/bin/bash
echo "npx $*" >> "$STUB_LOG"
mkdir -p .agents/skills/create-rule && echo "---" > .agents/skills/create-rule/SKILL.md
SH
    printf '#!/bin/sh\necho "claude $*" >> "$STUB_LOG"\n' > "$STUBS/claude"
    chmod +x "$STUBS/npx" "$STUBS/claude"
    export STUB_LOG="$TEST_TMP/stub.log"
    export PATH="$STUBS:$PATH"
}

teardown() {
    rm -rf "$TEST_TMP"
}

init() {
    "$PROJECT_DIR/bin/harness" init "$APP" "$@"
}

snapshot() {
    find "$1" -path "$1/.git" -prune -o -print | LC_ALL=C sort | while IFS= read -r path; do
        if [ -L "$path" ]; then echo "$path -> $(readlink "$path")"
        elif [ -f "$path" ]; then echo "$path $(cksum < "$path")"
        else echo "$path"
        fi
    done
}

laravel_app() {
    echo '{"require": {"laravel/framework": "^12.0"}}' > "$APP/composer.json"
    echo '{"scripts": {"build": "vite build", "lint": "eslint ."}}' > "$APP/package.json"
}

@test "init detects Laravel and seeds its docs, AGENTS.md, and CLAUDE.md" {
    laravel_app
    run init
    [[ "$status" -eq 0 ]] || return 1
    [[ "$output" == *"stack: laravel"* ]] || return 1
    [[ -f "$APP/docs/backend/thin-controllers-and-actions.md" ]] || return 1
    [[ -f "$APP/docs/database/postgres-migrations.md" ]] || return 1
    [[ ! -e "$APP/docs/mobile" ]] || return 1
    [[ "$(readlink "$APP/CLAUDE.md")" == "AGENTS.md" ]] || return 1
    grep -q 'php artisan test' "$APP/AGENTS.md" || return 1
    grep -q 'package.json scripts: `build`, `lint`' "$APP/AGENTS.md" || return 1
    grep -q '(docs/backend/thin-controllers-and-actions.md)' "$APP/AGENTS.md" || return 1
}

@test "init names the project's check script in AGENTS.md, with the lockfile's runner" {
    echo '{"scripts": {"check": "tsc && jest"}}' > "$APP/package.json"
    for pair in "bun.lock:bun run check" "pnpm-lock.yaml:pnpm run check" "yarn.lock:yarn run check" ":npm run check"; do
        rm -f "$APP/AGENTS.md" "$APP/bun.lock" "$APP/pnpm-lock.yaml" "$APP/yarn.lock"
        [[ -z "${pair%%:*}" ]] || touch "$APP/${pair%%:*}"
        run init --no-codely
        grep -qF "**Check:** \`${pair#*:}\`" "$APP/AGENTS.md" || { echo "$pair"; return 1; }
    done
}

@test "with check scripts in composer.json and package.json, AGENTS.md names both" {
    echo '{"require": {"laravel/framework": "^12.0"}, "scripts": {"check": "@test"}}' > "$APP/composer.json"
    echo '{"scripts": {"check": "tsc"}}' > "$APP/package.json"
    run init --no-codely
    grep -qF '**Check:** `composer check && npm run check`' "$APP/AGENTS.md" || return 1
    grep -qF 'Run it once, before the PR.' "$APP/AGENTS.md" || return 1
}

@test "init asks for a check script when there is none, even with a broken package.json" {
    laravel_app
    echo '{ not json' > "$APP/package.json"
    run init --no-codely
    [[ "$status" -eq 0 ]] || return 1
    grep -q 'TODO: add one `check` script' "$APP/AGENTS.md" || return 1
    [[ "$output" == *"no 'check' script"* ]] || return 1
}

@test "on a repo with its own AGENTS.md, init flags a check command it doesn't name" {
    echo '{"require": {"laravel/framework": "^12.0"}, "scripts": {"check": "@test"}}' > "$APP/composer.json"
    echo 'Run `composer check-platform-reqs` first.' > "$APP/AGENTS.md"
    run init --no-codely
    [[ "$output" == *'AGENTS.md doesn'\''t name the check command. Add: **Check:** `composer check`'* ]] || return 1
    echo '**Check:** `composer check`' >> "$APP/AGENTS.md"
    run init --no-codely
    [[ "$output" != *"doesn't name the check command"* ]] || return 1
}

@test "with Laravel Boost, a check command named in a guideline counts" {
    echo '{"require": {"laravel/framework": "^12.0"}, "scripts": {"check": "@test"}}' > "$APP/composer.json"
    echo '{"agents": ["claude_code"]}' > "$APP/boost.json"
    echo "<laravel-boost-guidelines>x</laravel-boost-guidelines>" > "$APP/AGENTS.md"
    mkdir -p "$APP/.ai/guidelines"
    echo 'Run `composer check` before finishing.' > "$APP/.ai/guidelines/checks.md"
    run init --no-codely
    [[ "$output" != *"doesn't name the check command"* ]] || return 1
}

@test "init detects Expo and seeds only mobile docs" {
    echo '{"dependencies": {"expo": "~55.0.0"}}' > "$APP/package.json"
    run init
    [[ "$output" == *"stack: expo"* ]] || return 1
    [[ -f "$APP/docs/mobile/expo-router-screens.md" ]] || return 1
    [[ -f "$APP/docs/mobile/native-config-and-permissions.md" && -f "$APP/docs/mobile/server-and-client-state.md" ]] || return 1
    grep -q "docs/mobile/server-and-client-state.md" "$APP/AGENTS.md" || return 1
    [[ ! -e "$APP/docs/backend" ]] || return 1
    grep -q 'npx expo start' "$APP/AGENTS.md" || return 1
}

@test "init detects a React web app with Go and Rust services" {
    echo '{"dependencies": {"react": "^19.0.0", "@inertiajs/react": "^2.0.0"}}' > "$APP/package.json"
    echo "module example.com/app" > "$APP/go.mod"
    touch "$APP/Cargo.toml"
    run init --no-codely
    [[ "$status" -eq 0 ]] || return 1
    [[ "$output" == *"stack: react go rust"* ]] || { echo "$output"; return 1; }
    [[ "$output" == *"set up the kitchen (momotombo-mode, setup-kitchen) for: react go rust"* ]] || return 1
}

@test "init detects plain PHP and native Android and iOS apps" {
    echo '{"require": {"php": "^8.4"}}' > "$APP/composer.json"
    mkdir -p "$APP/app" "$APP/App.xcodeproj"
    echo "plugins { alias(libs.plugins.android.application) }" > "$APP/app/build.gradle.kts"
    run init --no-codely
    [[ "$output" == *"stack: php android ios"* ]] || { echo "$output"; return 1; }
}

@test "init adds the Laravel kitchen config and never replaces an existing one" {
    laravel_app
    echo "<?php // mine" > "$APP/rector.php"
    run init --no-codely
    [[ "$status" -eq 0 ]] || return 1
    grep -q 'larastan/extension.neon' "$APP/phpstan.neon.dist" || return 1
    grep -qx "<?php // mine" "$APP/rector.php" || return 1
    [[ "$output" == *"rector.php exists (kept)"* ]] || return 1
}

@test "--stack overrides detection and rejects unknown stacks" {
    run init --stack laravel,expo
    [[ -f "$APP/docs/backend/thin-controllers-and-actions.md" && -f "$APP/docs/mobile/secure-storage-and-api.md" ]] || return 1
    run init --stack rails
    [[ "$status" -ne 0 ]] || return 1
    [[ "$output" == *"unknown stack 'rails'"* ]] || return 1
}

@test "init installs the Codely rule skill and no OpenSpec" {
    laravel_app
    run init
    grep -q 'skills@1.8.1 add CodelyTV/agent-harness --skill create-rule -a claude-code -a codex -y' "$STUB_LOG" || return 1
    grep -q 'run `create-rule`' "$APP/AGENTS.md" || return 1
    [[ ! -e "$APP/openspec" ]] || return 1
    ! grep -qi 'openspec' "$APP/AGENTS.md" || return 1
}

@test "a project with codely-doc-create keeps it and gets no second Codely skill" {
    mkdir -p "$APP/.agents/skills/codely-doc-create"
    echo "old" > "$APP/.agents/skills/codely-doc-create/SKILL.md"
    run init
    [[ "$status" -eq 0 ]] || return 1
    ! grep -q 'CodelyTV' "$STUB_LOG" 2>/dev/null || return 1
    [[ "$(cat "$APP/.agents/skills/codely-doc-create/SKILL.md")" == "old" ]] || return 1
    grep -q 'run `codely-doc-create`' "$APP/AGENTS.md" || return 1
}

@test "a Codely skill missing upstream is told apart from a network failure" {
    printf '#!/bin/sh\necho "x  [SKILLS_NO_MATCHING_SKILLS] No matching skills found for: create-rule"\nexit 1\n' > "$STUBS/npx"
    run init
    [[ "$status" -eq 0 ]] || return 1
    [[ "$output" == *"no longer has create-rule"* ]] || return 1
    [[ "$output" != *"network?"* ]] || return 1

    printf '#!/bin/sh\necho "[SKILLS_GIT_CLONE_FAILED] Failed to clone" >&2\nexit 1\n' > "$STUBS/npx"
    run init
    [[ "$status" -eq 0 ]] || return 1
    [[ "$output" == *"Codely skills failed to install (network?)"* ]] || return 1
    [[ "$output" != *"no longer has"* ]] || return 1
}

@test "init leaves a project's existing openspec folder alone" {
    laravel_app
    mkdir -p "$APP/openspec/specs/orders"
    echo "spec" > "$APP/openspec/specs/orders/spec.md"
    run init --no-codely
    [[ "$status" -eq 0 ]] || return 1
    grep -qx "spec" "$APP/openspec/specs/orders/spec.md" || return 1
}

@test "init never overwrites existing files and a re-run changes nothing" {
    laravel_app
    echo "# my agents" > "$APP/AGENTS.md"
    mkdir -p "$APP/docs/backend"
    echo "mine" > "$APP/docs/backend/thin-controllers-and-actions.md"

    run init
    [[ "$status" -eq 0 ]] || return 1
    grep -qx "# my agents" "$APP/AGENTS.md" || return 1
    grep -qx "mine" "$APP/docs/backend/thin-controllers-and-actions.md" || return 1

    before=$(snapshot "$APP")
    run init
    [[ "$output" != *"✓ "* ]] || return 1
    [[ "$(snapshot "$APP")" == "$before" ]] || { diff <(echo "$before") <(snapshot "$APP"); return 1; }
    [[ "$(grep -c 'skills@' "$STUB_LOG")" -eq 1 ]] || return 1
}

@test "init warns about a dangling CLAUDE.md link and finishes" {
    ln -s gone.md "$APP/CLAUDE.md"
    run init --no-codely
    [[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
    [[ "$output" == *"CLAUDE.md links to gone.md"* ]] || { echo "$output"; return 1; }
    [[ "$(readlink "$APP/CLAUDE.md")" == "gone.md" ]] || return 1
    [[ -f "$APP/AGENTS.md" ]] || return 1
}

@test "a Swift server package is not an iOS app; an iOS platform or an Xcode workspace is" {
    echo 'let package = Package(name: "Server", platforms: [.macOS(.v14)])' > "$APP/Package.swift"
    run init --no-codely --dry-run
    [[ "$output" == *"stack: none detected"* ]] || { echo "$output"; return 1; }

    echo 'let package = Package(name: "App", platforms: [.iOS(.v17)])' > "$APP/Package.swift"
    run init --no-codely --dry-run
    [[ "$output" == *"stack: ios"* ]] || { echo "$output"; return 1; }

    rm "$APP/Package.swift" && mkdir "$APP/App.xcworkspace"
    run init --no-codely --dry-run
    [[ "$output" == *"stack: ios"* ]] || { echo "$output"; return 1; }
}

@test "a bare React Native app gets a note instead of the web react stack" {
    echo '{"dependencies": {"react": "19.0.0", "react-native": "0.80.0"}}' > "$APP/package.json"
    run init --no-codely --dry-run
    [[ "$output" == *"stack: none detected"* ]] || { echo "$output"; return 1; }
    [[ "$output" == *"bare React Native"* ]] || { echo "$output"; return 1; }
}

@test "a monorepo's workspace packages count: pnpm-workspace.yaml and package.json workspaces" {
    echo '{"name": "root", "private": true}' > "$APP/package.json"
    printf 'packages:\n  - "apps/*"\n  - packages/*\n' > "$APP/pnpm-workspace.yaml"
    mkdir -p "$APP/apps/desktop" "$APP/packages/core"
    echo '{"dependencies": {"react": "19.0.0"}}' > "$APP/apps/desktop/package.json"
    echo '{"dependencies": {"zod": "4.0.0"}}' > "$APP/packages/core/package.json"
    run init --no-codely --dry-run
    [[ "$output" == *"stack: react"* ]] || { echo "$output"; return 1; }

    rm "$APP/pnpm-workspace.yaml"
    echo '{"name": "root", "workspaces": ["apps/*"]}' > "$APP/package.json"
    run init --no-codely --dry-run
    [[ "$output" == *"stack: react"* ]] || { echo "$output"; return 1; }

    echo '{"name": "root"}' > "$APP/package.json"
    run init --no-codely --dry-run
    [[ "$output" == *"stack: none detected"* ]] || { echo "$output"; return 1; }
}

@test "Laravel in require-dev counts as Laravel" {
    echo '{"require": {"php": "^8.4"}, "require-dev": {"laravel/framework": "^12.0"}}' > "$APP/composer.json"
    run init --no-codely --dry-run
    [[ "$output" == *"stack: laravel"* ]] || { echo "$output"; return 1; }
}

@test "the docs map encodes spaces in link targets" {
    echo "# mine" > "$APP/AGENTS.md"
    mkdir -p "$APP/docs"
    echo "# My notes" > "$APP/docs/my notes.md"
    run init --no-codely --dry-run
    [[ "$output" == *"- [My notes](docs/my%20notes.md)"* ]] || { echo "$output"; return 1; }
}

@test "init refuses to merge a standalone CLAUDE.md" {
    echo "# old claude instructions" > "$APP/CLAUDE.md"
    run init --no-codely
    [[ "$output" == *"CLAUDE.md exists as its own file"* ]] || return 1
    grep -q "old claude instructions" "$APP/CLAUDE.md" || return 1
}

@test "dry run changes nothing" {
    laravel_app
    run init --dry-run
    [[ "$status" -eq 0 ]] || return 1
    [[ "$output" == *"[dry-run] would create AGENTS.md"* ]] || return 1
    [[ ! -e "$APP/AGENTS.md" && ! -e "$APP/docs" ]] || return 1
    [[ ! -e "$STUB_LOG" ]] || return 1
}

@test "dry run on a repo with its own AGENTS.md lists the docs map it should have" {
    laravel_app
    echo "# mine" > "$APP/AGENTS.md"
    mkdir -p "$APP/docs/backend"
    printf '# Thin controllers\n' > "$APP/docs/backend/thin-controllers.md"
    run init --dry-run
    [[ "$output" == *"Make sure its docs map lists these existing docs"* ]] || return 1
    [[ "$output" == *"- [Thin controllers](docs/backend/thin-controllers.md)"* ]] || return 1
}

@test "with Laravel Boost, init writes the docs map as a Boost guideline and keeps it" {
    laravel_app
    echo '{"agents": ["claude_code"], "guidelines": true}' > "$APP/boost.json"
    echo "<laravel-boost-guidelines>x</laravel-boost-guidelines>" > "$APP/AGENTS.md"
    run init --no-codely
    [[ "$status" -eq 0 ]] || return 1
    grep -qx '# Docs map' "$APP/.ai/guidelines/docs-map.md" || return 1
    grep -q '(docs/backend/thin-controllers-and-actions.md)' "$APP/.ai/guidelines/docs-map.md" || return 1
    [[ "$output" == *"php artisan boost:update"* ]] || return 1
    [[ "$output" != *"Make sure its docs map lists"* ]] || return 1
    grep -qx "<laravel-boost-guidelines>x</laravel-boost-guidelines>" "$APP/AGENTS.md" || return 1

    echo "custom" > "$APP/.ai/guidelines/docs-map.md"
    run init --no-codely
    grep -qx "custom" "$APP/.ai/guidelines/docs-map.md" || return 1
}

@test "with Laravel Boost, init adds a dependencies guideline that points to the install criteria, and keeps it" {
    laravel_app
    run init --no-codely
    [[ ! -e "$APP/.ai/guidelines/dependencies.md" ]] || return 1

    echo '{"agents": ["claude_code"], "guidelines": true}' > "$APP/boost.json"
    run init --no-codely
    [[ "$status" -eq 0 ]] || return 1
    grep -q 'use-the-ecosystem' "$APP/.ai/guidelines/dependencies.md" || return 1
    grep -q "Do not change the application's dependencies without approval" "$APP/.ai/guidelines/dependencies.md" || return 1

    echo "custom" > "$APP/.ai/guidelines/dependencies.md"
    run init --no-codely
    grep -qx "custom" "$APP/.ai/guidelines/dependencies.md" || return 1
}

@test "dry run finishes on a repo with AGENTS.md and no docs folder" {
    laravel_app
    echo "# mine" > "$APP/AGENTS.md"
    run init --dry-run
    [[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
    [[ "$output" == *"Run without --dry-run to apply."* ]] || return 1
}

@test "with Laravel Boost and no AGENTS.md, the docs map is written once, as the Boost guideline" {
    laravel_app
    echo '{"agents": ["claude_code"]}' > "$APP/boost.json"
    run init --no-codely
    [[ "$status" -eq 0 ]] || return 1
    grep -q '(docs/backend/thin-controllers-and-actions.md)' "$APP/.ai/guidelines/docs-map.md" || return 1
    ! grep -q '(docs/backend/thin-controllers-and-actions.md)' "$APP/AGENTS.md" || return 1
    grep -q '.ai/guidelines/docs-map.md' "$APP/AGENTS.md" || return 1
}

@test "with Laravel Boost, a dry run writes no guideline" {
    laravel_app
    echo '{"agents": ["claude_code"]}' > "$APP/boost.json"
    run init --dry-run
    [[ "$output" == *"would write .ai/guidelines/docs-map.md"* ]] || return 1
    [[ ! -e "$APP/.ai" ]] || return 1
}

@test "init refuses to run on the harness itself" {
    run "$PROJECT_DIR/bin/harness" init "$PROJECT_DIR"
    [[ "$status" -ne 0 ]] || return 1
}

@test "a Laravel project without Boost is told to install it, and with Boost the Codely skill is skipped" {
    laravel_app
    run init --dry-run
    [[ "$output" == *"Laravel Boost is not installed. Add it: composer require laravel/boost --dev && php artisan boost:install"* ]] || return 1

    echo '{"agents": ["claude_code"]}' > "$APP/boost.json"
    run init
    [[ "$status" -eq 0 ]] || return 1
    [[ "$output" != *"Laravel Boost is not installed"* ]] || return 1
    ! grep -q 'CodelyTV' "$STUB_LOG" 2>/dev/null || return 1
    grep -q "record-rule" "$APP/.ai/guidelines/docs-map.md" || return 1
}

@test "an Expo project gets its own skills and plugins, in the project and not globally" {
    echo '{"dependencies": {"expo": "~58.0.0"}}' > "$APP/package.json"
    run init --dry-run
    [[ "$output" == *"would add expo skills: appllama-app-design-skill appllama-usage"* && ! -e "$STUB_LOG" ]] || { echo "$output"; return 1; }

    run init
    [[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
    grep -qx "npx -y skills@1.8.1 add Appllama/appllama-skills --skill appllama-app-design-skill --skill appllama-usage -a claude-code -a codex -y" "$STUB_LOG" || { cat "$STUB_LOG"; return 1; }
    grep -qx "claude plugin install expo@claude-plugins-official --scope project" "$STUB_LOG" || return 1
    grep -qx "claude plugin install skills@swmansion --scope project" "$STUB_LOG" || return 1
    ! grep -q "write-swift" "$STUB_LOG" || return 1

    mkdir -p "$APP/.agents/skills/appllama-app-design-skill"
    echo x > "$APP/.agents/skills/appllama-app-design-skill/SKILL.md"
    rm "$STUB_LOG"
    run init
    grep -q "add Appllama/appllama-skills --skill appllama-usage -a" "$STUB_LOG" || { cat "$STUB_LOG"; return 1; }
}

@test "other stacks don't get the Expo skills, and a failed install only warns" {
    echo '{"dependencies": {"react": "19.0.0"}}' > "$APP/package.json"
    run init
    ! grep -qE "appllama|write-swift|claude plugin" "$STUB_LOG" || { cat "$STUB_LOG"; return 1; }

    printf '#!/bin/sh\nexit 1\n' > "$STUBS/npx"
    cp "$STUBS/npx" "$STUBS/claude"
    run init --stack expo,ios
    [[ "$status" -eq 0 && "$output" == *"expo skills failed to install"* && "$output" == *"ios skills failed to install"* && "$output" == *"Expo plugins failed to install"* ]] || { echo "$output"; return 1; }
}
