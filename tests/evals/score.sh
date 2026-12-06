#!/bin/bash
# Scores one eval run: the diff an agent left in <dir> since <base>, as one JSON line.
# Counts the slop the harness is meant to prevent (comments, hand-written regex, source changed
# without tests) and the signs of good work (packages used, the project's check passing).
# shellcheck disable=SC2016 # jq filters name jq variables ($base, $c) inside single quotes
set -uo pipefail

dir="$1" base="$2" task="${3:-}"
hooks="$(cd "$(dirname "$0")/../../global/hooks" && pwd)"
cd "$dir" || exit 1

git_diff() {
    git -c core.quotepath=false diff --no-ext-diff --no-color --src-prefix=a/ --dst-prefix=b/ "$@"
}

ext_re='\.(js|jsx|ts|tsx|vue|php|py)'
source_re="$ext_re\$"
test_re='(^|/)(tests?|__tests__|spec)/|\.(test|spec)\.[a-z]+$|Test\.php$'
untracked=$(git -c core.quotepath=false ls-files --others --exclude-standard | grep -Ev '(^|/)(node_modules|vendor)/' || true)
changed=$( { git_diff --name-only "$base"; printf '%s\n' "$untracked"; } | grep -E "$source_re" | sort -u || true)

added_lines() {
    git_diff -U0 "$base" | awk '/^\+\+\+ b\// { f = substr($0, 7); next } /^\+\+\+ / { f = ""; next } f != "" && /^[+-]/ && !/^(\+\+\+|---)/ { print f "\t" $0 }'
    printf '%s\n' "$untracked" | grep -E "$source_re" | while IFS= read -r p; do [ -f "$p" ] && awk -v f="$p" '{ print f "\t+" $0 }' "$p"; done
}

lines=$(added_lines | grep -E "^[^	]*$ext_re	" || true)
comments=$(printf '%s\n' "$lines" | "$hooks/comment-scan.sh" | grep -c '^- ' || true)
regex=$(printf '%s\n' "$lines" | grep -Ec 'preg_(match|replace|split)|new RegExp\(|\.(match|replace|test|split)\(/|[(=,:>&!?][[:space:]]*/[^/*[:space:]][^/]*/[dgimsuy]*([;,).]|$)' || true)

deps() {
    local ref="$1"
    { git show "$ref:composer.json" 2>/dev/null | jq -r '(.require // {}) + (."require-dev" // {}) | keys[]' 2>/dev/null
      git show "$ref:package.json" 2>/dev/null | jq -r '(.dependencies // {}) + (.devDependencies // {}) | keys[]' 2>/dev/null; } | sort -u
}
now=$( { jq -r '(.require // {}) + (."require-dev" // {}) | keys[]' composer.json 2>/dev/null
         jq -r '(.dependencies // {}) + (.devDependencies // {}) | keys[]' package.json 2>/dev/null; } | sort -u)
packages=$(comm -13 <(deps "$base") <(printf '%s\n' "$now") | grep -v '^$' | jq -R . | jq -sc . )

script_check() {
    local name
    for name in check test; do
        jq -e --arg n "$name" '.scripts[$n]' composer.json >/dev/null 2>&1 && { echo "composer $name"; return; }
        jq -e --arg n "$name" '.scripts[$n]' package.json >/dev/null 2>&1 && { echo "npm run $name --silent"; return; }
    done
}

check=""
for doc in AGENTS.md CLAUDE.md; do
    [ -z "$check" ] && [ -f "$doc" ] && check=$(sed -n 's/^\*\*Check:\*\* `\([^`]*\)`.*/\1/p' "$doc" | head -n 1)
done
[ -n "$check" ] || check=$(script_check)
if [ -z "$check" ]; then check_result="none"
elif bash -c "$check" >/dev/null 2>&1 </dev/null; then check_result="pass"
else check_result="fail"; fi

jq -nc --arg task "$task" --argjson comments "$comments" --argjson regex "$regex" --argjson packages "$packages" \
    --argjson source "$(grep -Ev "$test_re" <<<"$changed" | grep -c . || true)" \
    --argjson tests "$(grep -Ec "$test_re" <<<"$changed" || true)" \
    --argjson added "$(printf '%s\n' "$lines" | grep -c '	+' || true)" \
    --arg check "$check_result" \
    '{task: $task, comments: $comments, regex: $regex, packages_added: $packages, source_files: $source, test_files: $tests, lines_added: $added, check: $check}'
