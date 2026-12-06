#!/bin/bash
# PostToolUse hook for file edits (Claude's Edit, MultiEdit, Write; Codex's apply_patch). Formats
# each edited file with the formatter the project or machine already has: Pint or PHP CS Fixer,
# Biome or Prettier, gofumpt or gofmt, rustfmt, ktlint, google-java-format, swift-format or
# SwiftFormat, clang-format. It only formats: lint fixes such as removing unused imports would
# undo work in progress, so lint runs in the project's fast check at the Stop gate. Never installs
# anything, never blocks, prints nothing. A project formatter runs only when it is installed: not
# tracked by git and resolving inside the repository's node_modules or vendor, so a cloned repository
# can't commit one that runs on every edit. Its committed config (prettier.config.js,
# .php-cs-fixer.php) is the project's own code and runs with it, as in the project's check.
set -uo pipefail

input=$(cat)
tool=$(jq -r '.tool_name // empty' <<<"$input")
cwd=$(jq -r '.cwd // empty' <<<"$input")
if [ -n "$cwd" ] && [ -d "$cwd" ]; then cd "$cwd" || exit 0; fi

edited_files() {
    case "$tool" in
        Edit|Write|MultiEdit) jq -r '.tool_input.file_path // empty' <<<"$input" ;;
        apply_patch)
            jq -r '.tool_input.command // empty' <<<"$input" |
                sed -n -e 's/^\*\*\* Add File: //p' -e 's/^\*\*\* Update File: //p' -e 's/^\*\*\* Move to: //p' ;;
    esac
}

nearest() {
    local dir="$1" name="$2"
    while [ -n "$dir" ] && [ "$dir" != / ]; do
        [ -f "$dir/$name" ] && { echo "$dir/$name"; return 0; }
        dir=$(dirname "$dir")
    done
    return 1
}

resolve() {
    local path="$1" target hops=0
    while [ -L "$path" ] && [ "$hops" -lt 40 ]; do
        target=$(readlink "$path")
        case "$target" in /*) path="$target" ;; *) path="$(dirname "$path")/$target" ;; esac
        hops=$((hops + 1))
    done
    [ ! -L "$path" ] || return 1
    echo "$(cd "$(dirname "$path")" 2>/dev/null && pwd -P)/$(basename "$path")"
}

installed() {
    local root="$1" bin="$1/$2" real top
    [ -x "$bin" ] || return 1
    top=$(cd "$root" && pwd -P) && real=$(resolve "$bin") || return 1
    case "$real" in "$top"/node_modules/*|"$top"/vendor/*) ;; *) return 1 ;; esac
    [ -z "$(git -C "$root" ls-files -- "$2" "${real#"$top"/}" 2>/dev/null)" ]
}

has_config() {
    local root="$1"; shift
    local name
    for name in "$@"; do [ -e "$root/$name" ] && return 0; done
    return 1
}

format() {
    local file="$1" dir root bin
    dir=$(cd "$(dirname "$file")" 2>/dev/null && pwd -P) || return 0
    root=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || root="$dir"
    file="$dir/$(basename "$file")"
    case "$file" in
        */node_modules/*|*/vendor/*|*/dist/*|*/build/*|*/.next/*|*/storage/*|*.min.js|*.min.css) return 0 ;;
    esac
    case "$file" in
        *.blade.php) ;;
        *.php)
            if installed "$root" vendor/bin/pint; then (cd "$root" && vendor/bin/pint -q "$file")
            elif installed "$root" vendor/bin/php-cs-fixer; then (cd "$root" && vendor/bin/php-cs-fixer fix -q "$file"); fi ;;
        *.js|*.jsx|*.ts|*.tsx|*.mjs|*.cjs|*.json|*.css|*.scss|*.vue|*.svelte|*.html|*.md|*.mdx|*.yml|*.yaml)
            if installed "$root" node_modules/.bin/biome && has_config "$root" biome.json biome.jsonc; then
                (cd "$root" && node_modules/.bin/biome format --write "$file")
            elif installed "$root" node_modules/.bin/prettier && { has_config "$root" .prettierrc .prettierrc.json .prettierrc.yml .prettierrc.yaml .prettierrc.js .prettierrc.cjs .prettierrc.mjs prettier.config.js prettier.config.cjs prettier.config.mjs prettier.config.ts || jq -e .prettier "$root/package.json" >/dev/null 2>&1; }; then
                (cd "$root" && node_modules/.bin/prettier --write --log-level silent --ignore-unknown "$file")
            fi ;;
        *.go)
            if command -v gofumpt >/dev/null; then gofumpt -w "$file"; elif command -v gofmt >/dev/null; then gofmt -w "$file"; fi ;;
        *.rs)
            bin=$(nearest "$dir" Cargo.toml) || return 0
            command -v rustfmt >/dev/null && rustfmt --edition "$(sed -n 's/^edition *= *"\(.*\)"/\1/p' "$bin" | head -n 1 | grep . || echo 2021)" "$file" ;;
        *.kt|*.kts)
            command -v ktlint >/dev/null && ktlint -F --relative "$file" ;;
        *.java)
            command -v google-java-format >/dev/null && google-java-format -r "$file" ;;
        *.swift)
            if has_config "$root" .swift-format && command -v swift >/dev/null; then swift format -i "$file"
            elif has_config "$root" .swiftformat && command -v swiftformat >/dev/null; then swiftformat --quiet "$file"; fi ;;
        *.m|*.mm|*.h)
            has_config "$root" .clang-format && command -v clang-format >/dev/null && clang-format -i "$file" ;;
    esac
}

while IFS= read -r file; do
    [ -n "$file" ] && [ -f "$file" ] || continue
    format "$file" >/dev/null 2>&1
done < <(edited_files)
exit 0
