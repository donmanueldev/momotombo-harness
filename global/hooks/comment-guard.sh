#!/bin/bash
# PostToolUse hook for file edits: Claude's Edit, MultiEdit, and Write, and Codex's apply_patch
# (matched through its Edit|Write aliases). It lists the comments an edit added to source code and
# asks the agent to keep only the ones momotombo-mode's code-says-what principle allows. Comments the edit
# only moved (present in the replaced text) don't count. The edit itself is never undone.
set -euo pipefail

input=$(cat)
tool=$(jq -r '.tool_name // empty' <<<"$input")

# One "path<TAB>+line" or "path<TAB>-line" per line the edit added or replaced.
edit_lines() {
    case "$tool" in
        Edit)
            jq -r '.tool_input | .file_path as $f
                | ((.new_string // "") | split("\n")[] | "\($f)\t+\(.)"),
                  ((.old_string // "") | split("\n")[] | "\($f)\t-\(.)")' <<<"$input" ;;
        MultiEdit)
            jq -r '.tool_input | .file_path as $f | .edits[]
                | ((.new_string // "") | split("\n")[] | "\($f)\t+\(.)"),
                  ((.old_string // "") | split("\n")[] | "\($f)\t-\(.)")' <<<"$input" ;;
        Write)
            local file
            file=$(jq -r '.tool_input.file_path' <<<"$input")
            jq -r '.tool_input | .file_path as $f | (.content // "") | split("\n")[] | "\($f)\t+\(.)"' <<<"$input"
            # The committed version, so rewriting a file doesn't count its old comments as new.
            { git -C "$(dirname "$file")" show "HEAD:./$(basename "$file")" 2>/dev/null || true; } | awk -v f="$file" '{ print f "\t-" $0 }' ;;
        apply_patch)
            jq -r '.tool_input.command // empty' <<<"$input" | awk '
                /^\*\*\* (Add|Update) File: / { file = $0; sub(/^\*\*\* (Add|Update) File: /, "", file); next }
                /^\*\*\* / { next }
                file != "" && /^[+-]/ { print file "\t" $0 }' ;;
    esac
}

findings=$(edit_lines | "$(dirname "$0")/comment-scan.sh")

[ -n "$findings" ] || exit 0

reason="This edit added comments. Momotombo code says what it does through names and structure (momotombo-mode, principles/code-says-what.md). Keep a comment below only if it states a non-obvious constraint or a why the code can't show; delete narration, banners, commented-out code, and TODOs, or rename, extract, or type the code so they aren't needed.
$findings"
jq -n --arg reason "$reason" '{decision: "block", reason: $reason}'
