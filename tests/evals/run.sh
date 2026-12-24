#!/bin/bash
# Runs every task in tasks/ against a product repository, each in its own disposable git worktree,
# and scores the result with score.sh. Costs tokens: run by hand, before and after a harness change,
# with the same repository and commit, and compare the two result files.
#
#   tests/evals/run.sh <product-repo> <label>        e.g. before, after
#
# EVAL_SETUP runs in each fresh worktree before the agent, so tests and the check can run there, for
# example: EVAL_SETUP='composer install -q && npm ci && cp "$APP_ENV_FILE" .env'.
# EVAL_AGENT sets the agent command; the task text is appended as the last argument. The default
# runs Claude Code headless with permissions bypassed, which is why each task gets a throwaway
# worktree and its settings deny pushes and GitHub writes.
set -euo pipefail

repo=$(cd "$1" && git rev-parse --show-toplevel)
label="$2"
here="$(cd "$(dirname "$0")" && pwd)"
setup="${EVAL_SETUP:-}"
base=$(git -C "$repo" rev-parse HEAD)
stamp=$(date +%Y%m%d-%H%M%S)
work="${TMPDIR:-/tmp}/harness-eval-$stamp"
results="$here/results/$label-$stamp.jsonl"
mkdir -p "$work" "$here/results"
echo '{"permissions": {"deny": ["Bash(git push *)", "Bash(git * push *)", "Bash(gh *)"]}}' > "$work/settings.json"
agent="${EVAL_AGENT:-claude -p --permission-mode bypassPermissions --settings $work/settings.json}"

for task in "$here"/tasks/*.md; do
    name=$(basename "$task" .md)
    tree="$work/$name"
    git -C "$repo" worktree add -q -b "eval/$label-$name-$stamp" "$tree" "$base"
    echo "== $name ($tree)"
    if [ -n "$setup" ] && ! (cd "$tree" && bash -c "$setup" > "$work/$name.setup.log" 2>&1); then
        echo "   setup failed, see $work/$name.setup.log"; continue
    fi
    (cd "$tree" && $agent "$(cat "$task")" > "$work/$name.log" 2>&1) || echo "   agent exited non-zero, see $work/$name.log"
    "$here/score.sh" "$tree" "$base" "$name" | tee -a "$results"
done

echo ""
echo "Results: $results"
echo "Worktrees are kept for review. Remove them with:"
echo "  for t in $work/*/; do git -C \"$repo\" worktree remove --force \"\$t\"; done; git -C \"$repo\" branch --list 'eval/$label-*-$stamp' | xargs git -C \"$repo\" branch -D"
