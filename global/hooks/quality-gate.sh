#!/bin/bash
# SessionStart and Stop hook for Claude and Codex. At session start it records a snapshot of the
# working tree, so the gate judges only what this session changed, never the user's earlier work.
# When the agent tries to stop with source changes since that snapshot, it checks them: no added
# comments (including files written through the shell, which the edit hook never sees), a test
# changed alongside the code, and the project's fast check passing. A failure sends the agent back
# with the findings, at most MAX_ROUNDS blocked stops in a row; then the diff is let through and
# the user is told. A diff with no source files, a diff already judged, a running `harness loop`,
# or MOMOTOMBO_GATE=off exits at once without output.
# shellcheck disable=SC2016 # jq filters name jq variables ($base, $c) inside single quotes
set -euo pipefail

MAX_ROUNDS=5
[ "${MOMOTOMBO_GATE:-on}" != off ] || exit 0

input=$(cat)
event=$(jq -r '.hook_event_name // "Stop"' <<<"$input")
cwd=$(jq -r '.cwd // empty' <<<"$input")
session=$(jq -r '.session_id // "default"' <<<"$input")
[ -n "$cwd" ] && [ -d "$cwd" ] || exit 0
cd "$cwd"
root=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
cd "$root"

state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/momotombo-harness"
key=$(tr -c 'A-Za-z0-9._\n' '-' <<<"$root")
file="$state_dir/gate/$key-$(tr -c 'A-Za-z0-9._\n' '-' <<<"$session").json"
mkdir -p "$state_dir/gate"
find "$state_dir/gate" -type f -mtime +7 -delete 2>/dev/null || true

index=$(mktemp "${TMPDIR:-/tmp}/momotombo-gate.XXXXXX")
trap 'rm -f "$index" "$index.lock"' EXIT
trap 'exit 143' TERM INT HUP

snapshot() {
    local real
    real=$(git rev-parse --git-path index)
    if [ -f "$real" ]; then cp "$real" "$index"; else rm -f "$index"; fi
    GIT_INDEX_FILE="$index" git add -A --ignore-errors . >/dev/null 2>&1 || true
    GIT_INDEX_FILE="$index" git write-tree 2>/dev/null
}

head_tree() {
    git rev-parse -q --verify 'HEAD^{tree}' 2>/dev/null || git hash-object -t tree /dev/null
}

git_diff() {
    git -c core.quotepath=false diff --no-ext-diff --no-color --src-prefix=a/ --dst-prefix=b/ "$@"
}

save() {
    jq "$@" "$file" > "$file.tmp" && mv "$file.tmp" "$file"
}

if [ "$event" = SessionStart ]; then
    if [ ! -f "$file" ]; then
        base=$(snapshot) || base=$(head_tree)
        jq -n --arg base "$base" '{base: $base, round: 0, judged: "", tests_warned: false}' > "$file"
    fi
    exit 0
fi

loop_key="$(tr -c 'A-Za-z0-9._\n' '-' <<<"$root")-$(printf '%s' "$root" | cksum | cut -d' ' -f1)"
[ -z "$(find "$state_dir/loops/$loop_key.json" -mmin -720 2>/dev/null)" ] || exit 0

[ -f "$file" ] || jq -n --arg base "$(head_tree)" '{base: $base, round: 0, judged: "", tests_warned: false}' > "$file"
base=$(jq -r .base "$file")
current=$(snapshot) || exit 0
[ "$current" != "$base" ] || exit 0
[ "$(jq -r .judged "$file")" != "$current" ] || exit 0

# shellcheck source=global/hooks/paths.sh
. "$(dirname "$(readlink "$0" || echo "$0")")/paths.sh"
source_re='\.(js|jsx|ts|tsx|mjs|cjs|vue|svelte|php|go|rs|swift|kt|kts|java|m|mm|dart|cs|css|scss|sh|bash|bats)$|(^|/)bin/[^/.]+$'
test_re='(^|/)(tests?|__tests__|spec|e2e|androidTest|[A-Za-z]+Tests)/|\.(test|spec)\.[a-z]+$|_test\.(go|rs)$|Tests?\.(php|kt|java|swift)$'
logic_re='\.(js|jsx|ts|tsx|mjs|cjs|vue|svelte|php|go|rs|swift|kt|kts|java|m|mm|dart|cs|sh|bash)$|(^|/)bin/[^/.]+$'

changed=$(git_diff --name-only "$base" "$current" | grep -E "$source_re" | grep -Ev "$skip_re" || true)
[ -n "$changed" ] || exit 0

findings=""

comments=$(git_diff -U0 "$base" "$current" | CHANGED="$changed" awk '
    BEGIN { n = split(ENVIRON["CHANGED"], paths, "\n"); for (i = 1; i <= n; i++) judged[paths[i]] = 1 }
    /^\+\+\+ b\// { file = substr($0, 7); if (!(file in judged)) file = ""; next }
    /^\+\+\+ / { file = ""; next }
    /^(\+\+\+|---) / { next }
    file != "" && /^[+-]/ { print file "\t" $0 }' | "$(dirname "$0")/comment-scan.sh")
[ -z "$comments" ] || findings+="Comments added in this diff (momotombo-mode, principles/code-says-what.md). Remove them, including the ones a generator wrote, or rename, extract, or type the code so they aren't needed:
$comments

"

logic_changed=$(grep -E "$logic_re" <<<"$changed" | grep -Ev "$test_re" || true)
tests_changed=$(grep -E "$test_re" <<<"$changed" || true)
if [ "$(jq -r .tests_warned "$file")" = false ] && [ -n "$logic_changed" ] && [ -z "$tests_changed" ]; then
    findings+="Source files changed and no test file did. Add the test that proves this behavior (momotombo-mode, playbooks/feature.md). If the change has no behavior to test (styling, copy, config) or the tests live in the same file (Rust \`#[cfg(test)]\`), say so in your reply; this reminder won't repeat.

"
    save '.tests_warned = true'
fi

fast=""
for doc in AGENTS.md CLAUDE.md; do
    [ -f "$doc" ] || continue
    fast=$(sed -n 's/^\*\*Fast check:\*\* `\([^`]*\)`.*/\1/p' "$doc" | head -n 1)
    [ -z "$fast" ] || break
done
if [ -z "$fast" ]; then
    parts=()
    if [ -f composer.json ] && jq -e '.scripts["check:fast"]' composer.json >/dev/null 2>&1; then parts+=("composer check:fast"); fi
    if [ -f package.json ] && jq -e '.scripts["check:fast"]' package.json >/dev/null 2>&1; then parts+=("npm run check:fast --silent"); fi
    if [ "${#parts[@]}" -gt 0 ]; then fast=$(printf '%s && ' "${parts[@]}"); fast=${fast% && }; fi
fi
if [ -n "$fast" ] && ! output=$(bash -c "$fast" 2>&1 </dev/null); then
    findings+="The fast check fails: \`$fast\`. Fix the code, not the check (principles/never-lower-the-bar.md). Last output:
$(tail -n 40 <<<"$output")
"
fi

if [ -z "$findings" ]; then
    save --arg c "$current" '.judged = $c | .round = 0'
    exit 0
fi

round=$(( $(jq -r .round "$file") + 1 ))
if [ "$round" -gt "$MAX_ROUNDS" ]; then
    save --arg c "$current" '.judged = $c | .round = 0'
    jq -n --arg m "Quality gate: this diff still fails after $MAX_ROUNDS rounds; it was let through. Ask the agent what is left, or run the project's check." '{systemMessage: $m}'
    exit 0
fi
save --argjson r "$round" '.round = $r'

reason="Quality gate, round $round of $MAX_ROUNDS: the work isn't ready to hand over. Fix these, then stop again. If something can't be fixed without the user, say what in your reply.

$findings"
jq -n --arg reason "$reason" '{decision: "block", reason: $reason}'
