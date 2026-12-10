#!/bin/bash
# Stop hook for Claude and Codex. While `harness loop start` has a loop running for this repository,
# each time the agent tries to stop it runs the loop's done command. If the command passes, the
# round limit is reached, or the command fails with the same output SAME_OUTPUT_LIMIT rounds in a
# row, the loop ends and the agent stops; otherwise the agent is sent back to work with the goal,
# the time since the loop started, and the command's failing output.
set -euo pipefail

SAME_OUTPUT_LIMIT=3

input=$(cat)
cwd=$(jq -r '.cwd // empty' <<<"$input")
[ -n "$cwd" ] && [ -d "$cwd" ] || exit 0
cd "$cwd"
root=$(git rev-parse --show-toplevel 2>/dev/null || pwd -P)
key="$(tr -c 'A-Za-z0-9._\n' '-' <<<"$root")-$(printf '%s' "$root" | cksum | cut -d' ' -f1)"
file="${XDG_STATE_HOME:-$HOME/.local/state}/momotombo-harness/loops/$key.json"
[ -f "$file" ] || exit 0
if [ -n "$(find "$file" -mmin +720)" ]; then
    rm -f "$file"
    exit 0
fi

goal=$(jq -r .goal "$file")
done_command=$(jq -r .done "$file")
max=$(jq -r .max "$file")
round=$(( $(jq -r .iteration "$file") + 1 ))

if result=$(cd "$root" && bash -c "$done_command" 2>&1); then
    rm -f "$file"
    echo "Loop finished in round $round: \`$done_command\` passes." >&2
    exit 0
fi

if [ "$round" -ge "$max" ]; then
    rm -f "$file"
    echo "Loop stopped after $max rounds; \`$done_command\` still fails. Report where it stands." >&2
    exit 0
fi

output_sum=$(printf '%s' "$result" | cksum | cut -d' ' -f1)
same=$(jq -r --arg sum "$output_sum" 'if .last_output == $sum then (.same_rounds // 1) + 1 else 1 end' "$file")
if [ "$same" -ge "$SAME_OUTPUT_LIMIT" ]; then
    rm -f "$file"
    echo "Loop stopped in round $round: \`$done_command\` failed with the same output $same rounds in a row. Report where it stands and what blocks it." >&2
    exit 0
fi

jq --argjson round "$round" --arg sum "$output_sum" --argjson same "$same" \
    '.iteration = $round | .last_output = $sum | .same_rounds = $same' "$file" > "$file.tmp" && mv "$file.tmp" "$file"
started=$(jq -r '.started // empty' "$file")
elapsed=""
[ -z "$started" ] || elapsed=", $(( ($(date +%s) - started) / 60 )) min since it started"
repeated=""
[ "$same" -lt 2 ] || repeated="
The output is the same as last round: the last change didn't move the check. Test the premise before another fix (momotombo-mode, principles/attack-the-premise.md). The loop ends if round $((round + 1)) fails the same way."
reason="Autonomous loop, round $round of $max$elapsed. The goal is not met yet: \`$done_command\` fails. Keep working toward it, following momotombo-mode; don't stop to ask.$repeated

Goal: $goal

Last output of \`$done_command\`:
$(tail -n 40 <<<"$result")"
jq -n --arg reason "$reason" '{decision: "block", reason: $reason}'
