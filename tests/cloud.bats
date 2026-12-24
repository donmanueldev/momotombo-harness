#!/usr/bin/env bats
# Tests for `harness cloud check` and the files `harness init` adds for cloud sessions.

setup() {
    PROJECT_DIR="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    TEST_TMP="$(cd "$(mktemp -d)" && pwd -P)"
    export HOME="$TEST_TMP/home"
    export GIT_CONFIG_GLOBAL="$TEST_TMP/gitconfig"
    APP="$HOME/work/shop"
    mkdir -p "$APP"
    git config --file "$GIT_CONFIG_GLOBAL" user.name Test
    git config --file "$GIT_CONFIG_GLOBAL" user.email test@example.com
    git -C "$APP" init -q -b main
}

teardown() {
    rm -rf "$TEST_TMP"
}

harness() { "$PROJECT_DIR/bin/harness" "$@"; }
init() { harness init "$APP" --no-codely "$@"; }
check() { harness cloud check "${1:-$APP}"; }

# A second project, so each case starts from an empty one.
fresh() {
    APP="$HOME/work/$1"
    mkdir -p "$APP"
    git -C "$APP" init -q -b main
}

# The first line for $APP must be exactly this.
verdict() {
    run check
    [[ "$status" -eq 0 && "${lines[0]}" == "$1" ]] || { echo "want: $1"; echo "$output"; return 1; }
}

# Committed, with an origin on GitHub that already has the branch. No network.
publish() {
    git -C "$APP" add -A
    git -C "$APP" commit -qm "Start"
    git -C "$APP" remote add origin git@github.com:acme/shop.git
    git -C "$APP" update-ref refs/remotes/origin/main HEAD
}

@test "init adds the attribution settings and the cloud rules, and a second run changes nothing" {
    run init --dry-run
    [[ "$status" -eq 0 && "$output" == *"would add .claude/settings.json"* && "$output" == *"would add .claude/rules/cloud.md"* && ! -e "$APP/.claude" ]] || { echo "$output"; return 1; }
    run init
    [[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
    jq -e '.attribution == {"commit": "", "pr": "", "sessionUrl": false}' "$APP/.claude/settings.json" >/dev/null || return 1
    cmp "$PROJECT_DIR/project/claude/rules/cloud.md" "$APP/.claude/rules/cloud.md" || return 1
    before=$(cat "$APP/.claude/settings.json" "$APP/.claude/rules/cloud.md")
    run init
    [[ "$status" -eq 0 && "$output" != *".claude/"* ]] || { echo "$output"; return 1; }
    [[ "$(cat "$APP/.claude/settings.json" "$APP/.claude/rules/cloud.md")" == "$before" ]] || return 1
}

@test "init merges attribution into the project's settings and never replaces what is there" {
    mkdir -p "$APP/.claude/rules"
    printf '{\n    "permissions": {\n        "deny": ["Read(x)"]\n    },\n    "attribution": {\n        "commit": "Mine"\n    }\n}\n' > "$APP/.claude/settings.json"
    echo "my rules" > "$APP/.claude/rules/cloud.md"
    run init
    [[ "$status" -eq 0 && "$output" == *".claude/settings.json (attribution added)"* ]] || { echo "$output"; return 1; }
    jq -e '. == {"permissions": {"deny": ["Read(x)"]}, "attribution": {"commit": "Mine", "pr": "", "sessionUrl": false}}' "$APP/.claude/settings.json" >/dev/null || return 1
    [[ "$(sed -n 2p "$APP/.claude/settings.json")" == '    "permissions": {' ]] || return 1
    [[ "$(cat "$APP/.claude/rules/cloud.md")" == "my rules" ]] || return 1
}

@test "init leaves settings it can't read alone, and warns when git ignores the cloud files" {
    mkdir -p "$APP/.claude"
    for bad in '{ // comment' '[]' '{"attribution": "none"}'; do
        printf '%s' "$bad" > "$APP/.claude/settings.json"
        run init
        [[ "$status" -eq 0 && "$output" == *".claude/settings.json is not a JSON object with an attribution object (kept)"* && "$(cat "$APP/.claude/settings.json")" == "$bad" ]] || { echo "$bad: $output"; return 1; }
    done
    fresh ignored
    echo ".claude/" > "$APP/.gitignore"
    run init
    [[ "$output" == *".claude/settings.json is git-ignored, so the cloud won't see it"* && "$output" == *".claude/rules/cloud.md is git-ignored"* ]] || { echo "$output"; return 1; }
}

@test "init keeps tabs, and never writes through a link or over a file named .claude" {
    mkdir -p "$APP/.claude"
    printf '{\n\t"model": "opus"\n}\n' > "$APP/.claude/settings.json"
    init >/dev/null
    [[ "$(sed -n 2p "$APP/.claude/settings.json")" == $'\t"model": "opus",' ]] || return 1

    echo '{"model": "opus"}' > "$HOME/mine.json"
    fresh linked-file
    mkdir -p "$APP/.claude/rules"
    ln -s "$HOME/mine.json" "$APP/.claude/settings.json"
    ln -s "$HOME/gone.md" "$APP/.claude/rules/cloud.md"
    run init
    [[ "$status" -eq 0 && "$output" == *".claude/settings.json is a symlink (kept)"* && "$output" == *"Next:"* ]] || { echo "$output"; return 1; }
    [[ "$(cat "$HOME/mine.json")" == '{"model": "opus"}' && ! -e "$HOME/gone.md" ]] || return 1
    publish
    run check
    [[ "$output" == *".claude/settings.json, .claude/rules/cloud.md not versioned"* ]] || { echo "$output"; return 1; }

    mkdir -p "$HOME/shared"
    fresh linked-dir
    ln -s "$HOME/shared" "$APP/.claude"
    run init
    [[ "$status" -eq 0 && "$output" == *".claude is not a plain folder (kept)"* && -z "$(ls -A "$HOME/shared")" ]] || { echo "$output"; return 1; }
    fresh plain-file
    echo x > "$APP/.claude"
    run init
    [[ "$status" -eq 0 && "$output" == *".claude is not a plain folder (kept)"* && "$(cat "$APP/.claude")" == x ]] || { echo "$output"; return 1; }
}

@test "a repository in ~/BN gets no cloud files and is never proposed, also through a link or a worktree" {
    mkdir -p "$HOME/BN/app"
    git -C "$HOME/BN/app" init -q -b main
    echo "module app" > "$HOME/BN/app/go.mod"
    git -C "$HOME/BN/app" add -A
    git -C "$HOME/BN/app" commit -qm "Start"
    git -C "$HOME/BN/app" worktree add -q "$HOME/work/tree" -b other
    ln -s "$HOME/BN/app" "$HOME/work/link"
    for dir in "$HOME/BN/app" "$HOME/work/tree" "$HOME/work/link"; do
        run harness init "$dir" --no-codely
        [[ "$status" -eq 0 && "$output" == *"~/BN repository: no cloud files"* && ! -e "$dir/.claude" ]] || { echo "$dir: $output"; return 1; }
        run check "$dir"
        [[ "$status" -eq 0 && "$output" == "Solo Mac: a ~/BN repository never goes to the cloud" ]] || { echo "$dir: $output"; return 1; }
    done
}

@test "cloud check says Nube for the stacks that run on Linux" {
    verdict "Nube: no stack found: nothing here needs the Mac" || return 1
    echo "module shop" > "$APP/go.mod"
    verdict "Nube: Go: nothing here needs the Mac" || return 1
    fresh web
    echo '{"require": {"laravel/framework": "^12.0"}}' > "$APP/composer.json"
    echo '{"dependencies": {"react": "19"}}' > "$APP/package.json"
    echo '{}' > "$APP/tsconfig.json"
    verdict "Nube: Laravel, React, TypeScript: nothing here needs the Mac" || return 1
}

@test "cloud check says Solo Mac for Xcode, Swift, local signing keys, and connected devices" {
    mkdir -p "$APP/Shop.xcodeproj"
    touch "$APP/Shop.xcodeproj/project.pbxproj" "$APP/App.swift"
    verdict "Solo Mac: needs Xcode and Swift" || return 1
    [[ "${#lines[@]}" -eq 1 ]] || return 1
    fresh accents
    mkdir -p "$APP/Diseño"
    touch "$APP/Diseño/App.swift"
    echo '{"devDependencies": {"prettier": "3"}}' > "$APP/package.json"
    verdict "Solo Mac: needs Xcode and Swift" || return 1
    fresh keys
    echo '*.p12' > "$APP/.gitignore"
    echo secret-bytes > "$APP/dist.p12"
    verdict "Solo Mac: needs local signing keys (dist.p12)" || return 1
    [[ "$output" != *secret-bytes* ]] || return 1
    fresh board
    touch "$APP/platformio.ini"
    verdict "Solo Mac: needs a connected device" || return 1
}

@test "cloud check says Mixto for Expo and for a cloud stack with a native part" {
    echo '{"dependencies": {"expo": "55", "react": "19", "react-native": "0.85"}}' > "$APP/package.json"
    mkdir -p "$APP/ios/Shop.xcodeproj" "$APP/node_modules/x"
    touch "$APP/ios/Shop.xcodeproj/project.pbxproj" "$APP/node_modules/x/x.ino"
    verdict "Mixto: Expo: logic, tests, and API in the cloud; on the Mac, the simulator or emulator" || return 1
    fresh mono
    mkdir -p "$APP/api" "$APP/ios"
    echo "module api" > "$APP/api/go.mod"
    touch "$APP/ios/App.swift"
    verdict "Mixto: Go: logic, tests, and API in the cloud; on the Mac, Xcode and Swift" || return 1
    fresh android
    # A match early in a lot of text must still count.
    mkdir -p "$APP/app"
    { echo 'plugins { id("com.android.application") }'; seq 1 40000; } > "$APP/app/build.gradle.kts"
    seq 1 40000 > "$APP/build.gradle.kts"
    verdict "Mixto: Android: logic, tests, and API in the cloud; on the Mac, the simulator or emulator" || return 1
}

@test "cloud check lists what is missing, prints no secret, and says when the repo is ready" {
    echo "module shop" > "$APP/go.mod"
    run check
    [[ "$output" == *"no 'origin' remote"* && "$output" == *"no commits yet"* && "$output" == *"1 changed file(s) not committed"* \
        && "$output" == *".claude/settings.json, .claude/rules/cloud.md not versioned: harness init"* && "$output" == *"no versioned AGENTS.md"* ]] || { echo "$output"; return 1; }

    init >/dev/null
    publish
    run check
    [[ "$output" == *"ready for: claude --cloud"* && "$output" != *"Missing"* ]] || { echo "$output"; return 1; }

    git -C "$APP" remote set-url origin https://user:s3cret@dev.azure.com/acme/shop
    echo x > "$APP/x"
    git -C "$APP" add x
    git -C "$APP" commit -qm "Add x"
    echo "KEY=v4lue" > "$APP/.env"
    echo .env >> "$APP/.git/info/exclude"
    run check
    [[ "$output" == *"'origin' is on dev.azure.com, not on github.com"* && "$output" == *"1 commit(s) of main not on GitHub: git push"* \
        && "$output" == *".env stays on this machine"* && "$output" != *s3cret* && "$output" != *v4lue* ]] || { echo "$output"; return 1; }
    git -C "$APP" checkout -qb feature/x
    run check
    [[ "$output" == *"branch feature/x is not on GitHub: git push -u origin feature/x"* ]] || { echo "$output"; return 1; }
}

@test "cloud check knows GitHub's addresses and never prints part of a password" {
    echo x > "$APP/x"
    publish
    for url in https://github.com/a/b https://user:s3cret@github.com/a/b git@github.com-work:a/b.git ssh://git@ssh.github.com:443/a/b.git 'https://u:p@s3cret@github.com/a/b' 'https://s3/cret@github.com/a/b'; do
        git -C "$APP" remote set-url origin "$url"
        run check
        [[ "$status" -eq 0 && "$output" != *"'origin'"* && "$output" != *s3* ]] || { echo "$url: $output"; return 1; }
    done
    git -C "$APP" remote set-url origin "$HOME/disk copy"
    run check
    [[ "$output" == *"'origin' is not on github.com"* ]] || { echo "$output"; return 1; }
}

@test "doctor warns when git would sign the commits as Claude" {
    GIT_AUTHOR_NAME=Claude GIT_AUTHOR_EMAIL=c@example.com run harness doctor
    [[ "$output" == *"commits here are authored by Claude"* ]] || { echo "$output"; return 1; }
    GIT_AUTHOR_NAME=Someone GIT_AUTHOR_EMAIL=c@example.com run harness doctor
    [[ "$output" != *"authored by Claude"* ]] || { echo "$output"; return 1; }
}

@test "cloud check on a folder prints one row per project, without its worktrees, and changes nothing" {
    echo "module shop" > "$APP/go.mod"
    init >/dev/null
    publish
    git -C "$APP" worktree add -q "$HOME/work/shop-tree" -b other
    mkdir -p "$HOME/work/group/app" "$HOME/work/notes"
    git -C "$HOME/work/group/app" init -q
    touch "$HOME/work/group/app/App.swift" "$HOME/work/notes/a.md"
    before=$(cd "$HOME/work" && find . | sort)
    run check "$HOME/work"
    [[ "$status" -eq 0 ]] || { echo "$output"; return 1; }
    grep -qE '^Nube +shop +0 +Go: ' <<<"$output" || { echo "$output"; return 1; }
    grep -qE '^Solo Mac +group/app +- +needs Xcode and Swift$' <<<"$output" || { echo "$output"; return 1; }
    grep -qE '^Nube +notes +1 ' <<<"$output" || { echo "$output"; return 1; }
    [[ "$output" != *shop-tree* && "$(grep -c '^Solo Mac\|^Nube\|^Mixto' <<<"$output")" -eq 3 ]] || { echo "$output"; return 1; }
    [[ "$(cd "$HOME/work" && find . | sort)" == "$before" ]] || return 1
}

@test "cloud needs its subcommand and an existing folder" {
    run harness cloud
    [[ "$status" -ne 0 && "$output" == *"usage: harness cloud check [dir]"* ]] || return 1
    run harness cloud push
    [[ "$status" -ne 0 && "$output" == *"usage: harness cloud check [dir]"* ]] || return 1
    run check "$HOME/nowhere"
    [[ "$status" -ne 0 && "$output" == *"no such directory"* ]] || return 1
}

@test "the versioned cloud files hold no email, and the README names the four author variables" {
    if grep -rnE '[A-Za-z0-9._-]+@[A-Za-z0-9-]+\.[a-z]+' "$PROJECT_DIR/project/claude"; then return 1; fi
    for name in GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL; do
        grep -q "^$name=<your " "$PROJECT_DIR/README.md" || return 1
        grep -q "$name" "$PROJECT_DIR/project/claude/rules/cloud.md" || return 1
    done
}

@test "the commands that measure the load work on macOS" {
    [[ "$(uname)" == Darwin ]] || skip "macOS only"
    block=$(sed -n '/```bash/,/```/p' "$PROJECT_DIR/skills/momotombo-mode/playbooks/heavy-work.md" | grep -v '```' | sed 's/#.*//')
    [[ "$(grep -c . <<<"$block")" -eq 5 ]] || return 1
    while IFS= read -r line; do
        run bash -c "$line"
        [[ "$status" -eq 0 && -n "$output" ]] || { echo "$line: $output"; return 1; }
    done <<<"$block"
}

@test "the cloud rules stand on their own, and this repository carries them too" {
    rules="$PROJECT_DIR/project/claude/rules/cloud.md"
    for text in 'type(scope): imperative summary' 'Never read or print' 'shared or production data' "only on the user's machine"; do
        grep -qF "$text" "$rules" || { echo "$text"; return 1; }
    done
    cmp "$rules" "$PROJECT_DIR/.claude/rules/cloud.md" || return 1
    jq -e '.attribution == {"commit": "", "pr": "", "sessionUrl": false}' "$PROJECT_DIR/.claude/settings.json" >/dev/null || return 1
    init >/dev/null
    ! grep -n 'global harness rules' "$APP/AGENTS.md" || return 1
    grep -qF 'type(scope): summary' "$APP/AGENTS.md" || return 1
}
