#!/bin/bash
# SessionStart and Stop hook for Claude and Codex. At session start it records a snapshot of the
# working tree, so the gate judges only what this session changed, never the user's earlier work.
# When the agent tries to stop with source changes since that snapshot, it checks them: each added
# comment listed once for the agent to keep or delete (including files written through the shell,
# which the edit hook never sees), a test changed alongside the code, and the fast check passing.
# A failure sends the agent back with the findings, at most MAX_ROUNDS blocked stops in a row; then
# the diff is let through and the user is told. A diff with no source files, a diff already judged, a running `harness loop`,
# or MOMOTOMBO_GATE=off exits at once without output. The fast check comes only from the committed
# AGENTS.md, CLAUDE.md, or package.json/composer.json scripts, never from a version this session
# edited; it passes the Bash guard first and is killed after MOMOTOMBO_FAST_TIMEOUT seconds (600).
# Residual risk: a repository whose committed check is malicious still runs it, as `npm test` would.
# shellcheck disable=SC2016 # jq filters name jq variables ($base, $c) inside single quotes
set -euo pipefail

MAX_ROUNDS=5
FAST_TIMEOUT=${MOMOTOMBO_FAST_TIMEOUT:-600}
hooks_dir=$(cd "$(dirname "$(readlink "$0" || echo "$0")")" && pwd)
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
check_pid=""
trap 'rm -f "$index" "$index.lock" "$index.out" "$index.timeout"; [ -z "$check_pid" ] || kill -TERM -- "-$check_pid" 2>/dev/null; true' EXIT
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
. "$hooks_dir/paths.sh"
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
    file != "" && /^[+-]/ { print file "\t" $0 }' | "$hooks_dir/comment-scan.sh" 1000 |
    jq -R -r -n --slurpfile state "$file" '($state[0].comments_shown // []) as $seen
        | [inputs | select(. as $c | any($seen[]; . == $c) | not)] | .[:10][]')
if [ -n "$comments" ]; then
    findings+="Comments added in this diff (momotombo-mode, principles/code-says-what.md). Keep the ones that state a non-obvious constraint or a why the code can't show; delete narration, banners, commented-out code, and TODOs, including the ones a generator wrote. Each comment is listed once:
$comments

"
    save --arg c "$comments" '.comments_shown = ((.comments_shown // []) + ($c | split("\n")))'
fi

logic_changed=$(grep -E "$logic_re" <<<"$changed" | grep -Ev "$test_re" || true)
tests_changed=$(grep -E "$test_re" <<<"$changed" || true)
if [ "$(jq -r .tests_warned "$file")" = false ] && [ -n "$logic_changed" ] && [ -z "$tests_changed" ]; then
    findings+="Source files changed and no test file did. Add the test that proves this behavior (momotombo-mode, playbooks/feature.md). If the change has no behavior to test (styling, copy, config) or the tests live in the same file (Rust \`#[cfg(test)]\`), say so in your reply; this reminder won't repeat.

"
    save '.tests_warned = true'
fi

read_at() {
    if [ "$1" = HEAD ]; then git show "HEAD:$2" 2>/dev/null || true; else cat "$2" 2>/dev/null || true; fi
}

fast_spec() {
    local doc line
    for doc in AGENTS.md CLAUDE.md; do
        line=$(read_at "$1" "$doc" | sed -n 's/^\*\*Fast check:\*\* `\([^`]*\)`.*/\1/p' | head -n 1)
        if [ -n "$line" ]; then jq -nc --arg c "$line" '{run: $c, guard: [$c]}'; return 0; fi
    done
    { read_at "$1" composer.json | jq -c '{tool: "composer check:fast", scripts}' 2>/dev/null || true
      read_at "$1" package.json | jq -c '{tool: "npm run check:fast --silent", scripts}' 2>/dev/null || true; } |
        jq -sc 'map(select(.scripts["check:fast"]?)) | {
            run: (map(.tool) | join(" && ")),
            guard: (map(.tool) + [.[].scripts | to_entries[] | select(.key | test("^(pre|post)?check:fast$"))
                | .value | if type == "array" then .[] else . end | tostring]),
            scripts: map(.scripts)}'
}

run_fast() {
    local status timer
    set -m
    bash -c "$1" > "$index.out" 2>&1 </dev/null &
    check_pid=$!
    (sleep "$FAST_TIMEOUT"; touch "$index.timeout"; kill -TERM -- "-$check_pid") >/dev/null 2>&1 &
    timer=$!
    set +m
    wait "$check_pid" && status=0 || status=$?
    kill -TERM -- "-$timer" 2>/dev/null || true
    check_pid=""
    return "$status"
}

head_spec=$(fast_spec HEAD)
fast=$(jq -r .run <<<"$head_spec")
fast_warned=$(jq -r '.fast_warned // false' "$file")
not_run=""
if [ "$head_spec" != "$(fast_spec work)" ]; then
    not_run="The fast check in the working tree (AGENTS.md, CLAUDE.md, or the package.json or composer.json scripts) differs from the committed one, so the gate didn't run either: a check written in this session runs once the user commits it."
elif [ -n "$fast" ]; then
    while IFS= read -r command; do
        why=$(jq -n --argjson c "$command" --arg d "$root" '{tool_input: {command: $c}, cwd: $d}' |
            "$hooks_dir/guard-bash.sh" 2>&1 >/dev/null) && continue
        not_run="The fast check \`$fast\` wasn't run: $why"
        break
    done < <(jq -c '.guard[]' <<<"$head_spec")
fi
if [ -n "$not_run" ]; then
    if [ "$fast_warned" = false ]; then
        findings+="$not_run Tell the user in your reply; this reminder won't repeat.

"
        save '.fast_warned = true'
    fi
elif [ -n "$fast" ] && ! run_fast "$fast"; then
    output=$(tail -n 40 "$index.out")
    [ ! -f "$index.timeout" ] || output="Stopped: it timed out after ${FAST_TIMEOUT}s.
$output"
    findings+="The fast check fails: \`$fast\`. Fix the code, not the check (principles/never-lower-the-bar.md). Last output:
$output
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
