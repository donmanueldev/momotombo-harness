#!/bin/bash
# SessionStart and Stop hook for Claude and Codex. In light mode, the default, it exits at once: it
# doesn't run or block anything. `harness mode strict` turns it on; MOMOTOMBO_GATE=on|off overrides
# the mode. In strict mode it records a snapshot of the working tree at session start, so it judges
# only what this session changed, and when the agent tries to stop with source changes since then, it
# runs the project's fast check. A failure sends the agent back with the output, at most MAX_ROUNDS
# times in a row; then the diff is let through and the user is told. A diff with no source files, a
# diff already judged, or a running `harness loop` exits without output. The fast check comes only
# from the committed AGENTS.md, CLAUDE.md, or package.json/composer.json scripts, never from a version
# this session edited; it passes the Bash guard first and is killed after MOMOTOMBO_FAST_TIMEOUT
# seconds (600). Residual risk: a repository whose committed check is malicious still runs it, as
# `npm test` would.
# shellcheck disable=SC2016 # jq filters name jq variables ($base, $c) inside single quotes
set -euo pipefail

input=$(cat) # read it even in light mode, or the tool writing it gets a broken pipe
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/momotombo-harness"
case "${MOMOTOMBO_GATE:-}" in
    off) exit 0 ;;
    "") [ "$(cat "$state_dir/mode" 2>/dev/null)" = strict ] || exit 0 ;;
esac

MAX_ROUNDS=2
FAST_TIMEOUT=${MOMOTOMBO_FAST_TIMEOUT:-600}
hooks_dir=$(cd "$(dirname "$(readlink "$0" || echo "$0")")" && pwd)

event=$(jq -r '.hook_event_name // "Stop"' <<<"$input")
cwd=$(jq -r '.cwd // empty' <<<"$input")
session=$(jq -r '.session_id // "default"' <<<"$input")
[ -n "$cwd" ] && [ -d "$cwd" ] || exit 0
cd "$cwd"
root=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
cd "$root"

key=$(tr -c 'A-Za-z0-9._\n' '-' <<<"$root")
file="$state_dir/gate/$key-$(tr -c 'A-Za-z0-9._\n' '-' <<<"$session").json"
mkdir -p "$state_dir/gate"
find "$state_dir/gate" -type f -mtime +7 -delete 2>/dev/null || true

index=$(mktemp "${TMPDIR:-/tmp}/momotombo-gate.XXXXXX")
check_pid=""
timer=""
clean_up() {
    local group
    rm -f "$index" "$index.lock" "$index.out" "$index.timeout"
    for group in $check_pid $timer; do kill -TERM -- "-$group" 2>/dev/null || true; done
}
clean_on_exit() {
    trap clean_up EXIT
    trap 'exit 143' TERM INT HUP
}
clean_on_exit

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

save() {
    jq "$@" "$file" > "$file.tmp" && mv "$file.tmp" "$file"
}

if [ "$event" = SessionStart ]; then
    if [ ! -f "$file" ]; then
        base=$(snapshot) || base=$(head_tree)
        jq -n --arg base "$base" '{base: $base, round: 0, judged: ""}' > "$file"
    fi
    exit 0
fi

loop_key="$(tr -c 'A-Za-z0-9._\n' '-' <<<"$root")-$(printf '%s' "$root" | cksum | cut -d' ' -f1)"
[ -z "$(find "$state_dir/loops/$loop_key.json" -mmin -720 2>/dev/null)" ] || exit 0

[ -f "$file" ] || jq -n --arg base "$(head_tree)" '{base: $base, round: 0, judged: ""}' > "$file"
base=$(jq -r .base "$file")
current=$(snapshot) || exit 0
[ "$current" != "$base" ] || exit 0
[ "$(jq -r .judged "$file")" != "$current" ] || exit 0

# shellcheck source=global/hooks/paths.sh
. "$hooks_dir/paths.sh"
source_re='\.(js|jsx|ts|tsx|mjs|cjs|vue|svelte|php|go|rs|swift|kt|kts|java|m|mm|dart|cs|css|scss|sh|bash|bats)$|(^|/)bin/[^/.]+$'

changed=$(git -c core.quotepath=false diff --name-only "$base" "$current" | grep -E "$source_re" | grep -Ev "$skip_re" || true)
[ -n "$changed" ] || exit 0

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
    local status
    set -m
    bash -c "$1" > "$index.out" 2>&1 </dev/null &
    check_pid=$!
    # Forked without the traps: a new subshell that still has them loses the TERM below, or cleans up.
    trap - EXIT TERM INT HUP
    (sleep "$FAST_TIMEOUT"; touch "$index.timeout"; kill -TERM -- "-$check_pid") >/dev/null 2>&1 &
    timer=$!
    clean_on_exit
    set +m
    wait "$check_pid" && status=0 || status=$?
    kill -TERM -- "-$timer" 2>/dev/null || true
    check_pid=""
    timer=""
    return "$status"
}

head_spec=$(fast_spec HEAD)
fast=$(jq -r .run <<<"$head_spec")
not_run=""
if [ "$head_spec" != "$(fast_spec work)" ]; then
    not_run="the fast check in the working tree (AGENTS.md, CLAUDE.md, or the package.json or composer.json scripts) differs from the committed one, so neither ran: a check written in this session runs once you commit it."
elif [ -n "$fast" ]; then
    while IFS= read -r command; do
        why=$(jq -n --argjson c "$command" --arg d "$root" '{tool_input: {command: $c}, cwd: $d}' |
            "$hooks_dir/guard-bash.sh" 2>&1 >/dev/null) && continue
        not_run="the fast check \`$fast\` wasn't run: $why"
        break
    done < <(jq -c '.guard[]' <<<"$head_spec")
fi

if [ -n "$not_run" ] || [ -z "$fast" ] || run_fast "$fast"; then
    save --arg c "$current" '.judged = $c | .round = 0'
    if [ -n "$not_run" ] && [ "$(jq -r '.fast_warned // false' "$file")" = false ]; then
        save '.fast_warned = true'
        jq -n --arg m "Quality gate: $not_run" '{systemMessage: $m}'
    fi
    exit 0
fi

output=$(tail -n 40 "$index.out")
[ ! -f "$index.timeout" ] || output="Stopped: it timed out after ${FAST_TIMEOUT}s.
$output"
round=$(( $(jq -r .round "$file") + 1 ))
if [ "$round" -gt "$MAX_ROUNDS" ]; then
    save --arg c "$current" '.judged = $c | .round = 0'
    jq -n --arg m "Quality gate: this diff still fails after $MAX_ROUNDS rounds; it was let through. Ask the agent what is left, or run the project's check." '{systemMessage: $m}'
    exit 0
fi
save --argjson r "$round" '.round = $r'

reason="Quality gate, round $round of $MAX_ROUNDS: the fast check \`$fast\` fails. Fix the code, not the check, then stop again. If it can't be fixed without the user, say what in your reply. Last output:
$output"
jq -n --arg reason "$reason" '{decision: "block", reason: $reason}'
