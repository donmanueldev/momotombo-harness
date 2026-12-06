#!/bin/bash
# PostToolUse hook for file edits: Claude's Edit, MultiEdit, and Write, and Codex's apply_patch
# (matched through its Edit|Write aliases). It lists the comments an edit added to source code and
# asks the agent to remove them, per momotombo-mode's code-says-what principle. Comments the edit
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

reason="This edit added comments. Momotombo code says what it does through names and structure (momotombo-mode, principles/code-says-what.md). Remove each comment below, or rename, extract, or type the code so it isn't needed. Keep one only if it is a license header, a public API doc, an issue link, or a why forced by something outside the code (vendor, platform, protocol), and say which in your reply.
$findings"
jq -n --arg reason "$reason" '{decision: "block", reason: $reason}'
