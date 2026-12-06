#!/bin/bash
# PreToolUse hook for Claude's Read, Grep, and Glob tools: blocks dotenv files that hold secrets,
# anywhere on disk. Exit 2 = block; stderr goes back to the agent.
set -u

block() {
    echo "Blocked by the harness guard: $1. If it is really intended, ask the user to run it themselves." >&2
    exit 2
}

# shellcheck source=global/hooks/secret-paths.sh
. "$(dirname "$(readlink "$0" || echo "$0")")/secret-paths.sh" || block "secret-paths.sh is missing next to the read guard (run harness install)"

command -v jq >/dev/null 2>&1 || block "jq is not installed, so the guard can't read the tool input (brew install jq)"
fields=$(jq -r '[.tool_name, .tool_input.file_path, .tool_input.path, .tool_input.glob, .tool_input.pattern]
    | map(. // "" | tostring) | join("\u001f")' 2>/dev/null) || block "the hook input is not valid JSON"
IFS=$'\x1f' read -r tool file_path path glob pattern <<<"$fields"

check() {
    [ -n "$1" ] && is_secret_env "$1" && block "reading $1 would expose secrets; ask the user for the values you need"
    return 0
}

case "$tool" in
    Read) check "$file_path" ;;
    Grep) check "$path"; check "$glob" ;;
    Glob) check "$path"; check "$pattern" ;;
esac
exit 0
