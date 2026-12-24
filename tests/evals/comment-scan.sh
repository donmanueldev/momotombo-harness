#!/bin/bash
# Comment detector for score.sh.
# Reads "path<TAB>+line" for added lines and "path<TAB>-line" for removed ones, and prints
# "- path: comment" for each comment that was added (not just moved), at most $1 (default 10).
set -euo pipefail
# Generated and vendored paths, which the scorer doesn't judge.
skip_re='(^|/)(node_modules|vendor|dist|build|\.next|storage|\.expo|components/ui)/|\.d\.ts$|\.min\.(js|css)$'

MAX="${1:-10}" SKIP="$skip_re" exec awk '
    function ext(path,    e) { e = tolower(path); sub(/.*\//, "", e); if (e ~ /\.blade\.php$/) return "blade"; sub(/.*\./, "", e); return e }
    function family(e) {
        if (e ~ /^(js|jsx|ts|tsx|mjs|cjs|go|rs|swift|kt|kts|java|dart|c|cc|cpp|h|m|mm|cs)$/) return "c"
        if (e ~ /^(css|scss|less)$/) return "css"
        if (e == "php") return "php"
        if (e ~ /^(py|rb)$/) return "hash"
        if (e ~ /^(vue|svelte|html)$/) return "markup"
        if (e == "blade") return "blade"
        return ""
    }
    function unquoted(s,    d, q) { d = gsub(/"/, "&", s); q = gsub(sprintf("%c", 39), "&", s); return d % 2 == 0 && q % 2 == 0 }
    function comment(line, fam,    t) {
        t = line; sub(/^[ \t]+/, "", t)
        if (fam == "c" || fam == "php" || fam == "markup" || fam == "blade") {
            if (t ~ /^(\/\/|\/\*|\{\/\*|\*([ \t]|$))/) return t
            if (match(line, /([;,){}]|\])[ \t]+(\/\/[ \t]|\/\*)/)) return substr(line, RSTART + 1)
        }
        if (fam == "css" && t ~ /^(\/\*|\/\/)/) return t
        if (fam == "php") {
            if (t ~ /^#[^\[!]/) return t
            if (match(line, /[;,){}][ \t]+#[ \t]/)) return substr(line, RSTART + 1)
        }
        if (fam == "hash") {
            if (t ~ /^#/ && t !~ /^#!/) return t
            if (match(line, /[^ \t][ \t]+#[ \t]/) && unquoted(substr(line, 1, RSTART))) return substr(line, RSTART + 1)
        }
        if ((fam == "markup" || fam == "blade") && t ~ /^<!--/) return t
        if (fam == "blade" && t ~ /^\{\{--/) return t
        return ""
    }
    function allowed(c,    body) {
        body = c; gsub(/^[ \t]*(\/\/+|\/\*+|\*+|#+|<!--|\{\{--)[ \t]*/, "", body); gsub(/[ \t]*(\*\/|-->|--\}\})[ \t]*$/, "", body)
        if (body == "" || body == "*") return 1
        if (body ~ /^@(param|return|var|template|extends|implements|property|method|throws|use|mixin|see|deprecated|internal|api|phpstan|psalm)/) return 1
        if (body ~ /(eslint-|prettier-ignore|biome-ignore|@ts-|phpstan-|phpcs:|noqa|type: ignore|pyright:|ruff:|istanbul ignore|c8 ignore|swiftlint:|nolint|SPDX-|[Cc]opyright|[Ll]icense|https?:\/\/)/) return 1
        if (body ~ /^(-\*-|<reference |go:[a-z]+|\+build |swift-tools-version:|MARK:|#?(end)?region([ \t]|$)|frozen_string_literal:|pragma: no cover)/) return 1
        return 0
    }
    {
        tab = index($0, "\t"); path = substr($0, 1, tab - 1); kind = substr($0, tab + 1, 1); line = substr($0, tab + 2)
        if (path ~ ENVIRON["SKIP"]) next
        fam = family(ext(path)); if (fam == "") next
        c = comment(line, fam); if (c == "") next
        if (ext(path) == "rs" && path ~ /(^|\/)crates\// && c ~ /^\/\/[\/!]/) next
        key = path SUBSEP c
        if (kind == "-") { replaced[key] = 1; next }
        if (allowed(c)) next
        if (!(key in seen)) { seen[key] = 1; order[++n] = key; shown[key] = path ": " c }
    }
    END { for (i = 1; i <= n && shown_count < ENVIRON["MAX"] + 0; i++) if (!(order[i] in replaced)) { print "- " shown[order[i]]; shown_count++ } }'
