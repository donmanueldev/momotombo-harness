#!/bin/bash
# PreToolUse hook for the Bash tool (Claude and Codex, main session and subagents).
# Blocks commands that bypass safeguards or destroy work. Exit 2 = block; stderr goes back to the agent.
# Bash 3.2 compatible: no associative arrays.
set -u

block() {
    echo "Blocked by the harness guard: $1. If it is really intended, ask the user to run it themselves." >&2
    exit 2
}

command -v jq >/dev/null 2>&1 || block "jq is not installed, so the guard can't read the command (brew install jq)"
input=$(cat)
command=$(jq -r '.tool_input.command // empty' <<<"$input" 2>/dev/null) || block "the hook input is not valid JSON"
cwd=$(jq -r '.cwd // empty' <<<"$input" 2>/dev/null)
[ -n "$command" ] || exit 0
[ -n "$cwd" ] || cwd=$PWD

# Drop heredoc bodies (commit messages, PR bodies, file contents): they are data, not commands,
# unless the line feeds them to a shell. A `<<` after a word character is arithmetic (1<<n),
# not a heredoc. A body whose terminator never comes is kept, so a stray `<<` in prose can't
# hide the commands after it.
body_free=$(awk -v q="'" '
    skip {
        held = held $0 "\n"
        t = $0; gsub(/^[ \t]+|[ \t]+$/, "", t)
        if (t == word) { skip = 0; held = "" }
        next
    }
    { print }
    match($0, "(^|[^<A-Za-z0-9_)])<<-?[ \t]*[\"" q "]?[A-Za-z_][A-Za-z0-9_]*") {
        word = substr($0, RSTART, RLENGTH)
        sub("^[^<]?<<-?[ \t]*[\"" q "]?", "", word)
        skip = 1
        n = split($0, w, /[ \t|;&()<>]+/)
        for (k = 1; k <= n; k++) {
            x = w[k]; gsub("[\"" q "\\\\]", "", x); sub(/.*\//, "", x)
            if (x ~ /^(sh|bash|zsh|dash|ksh|fish|ssh|eval|source|\.)$/) skip = 0
        }
    }
    END { if (skip) printf "%s", held }' <<<"$command")

# Resolve quoting left to right, drop backslash escapes and comments. In flat mode every quoted
# string is inlined. In data mode a quoted string stays one placeholder word (Q), so a message
# can't split a command in two or pass for one, unless it is a single plain word ("git", '.env').
words() {
    awk -v mode="$1" -v q="'" '
        function word(s, run) {
            if (mode == "flat" || run || (s != "" && s !~ /[ \t\n;|&<>()`]/)) return s
            return "Q"
        }
        { s = s (NR > 1 ? "\n" : "") $0 }
        END {
            n = length(s); i = 1
            while (i <= n) {
                c = substr(s, i, 1)
                if (c == "\\") { out = out substr(s, i + 1, 1); i += 2; continue }
                if (c == "#" && (i == 1 || substr(s, i - 1, 1) ~ /[ \t\n;&|()]/)) {
                    while (i <= n && substr(s, i, 1) != "\n") i++
                    continue
                }
                if (c == q || (c == "$" && substr(s, i + 1, 1) == q)) {
                    ansi = (c == "$"); i += ansi + 1; str = ""
                    while (i <= n && substr(s, i, 1) != q) {
                        if (ansi && substr(s, i, 1) == "\\") { str = str substr(s, i, 2); i += 2; continue }
                        str = str substr(s, i, 1); i++
                    }
                    out = out word(str, 0); i++; continue
                }
                if (c == "\"") {
                    i++; str = ""; run = 0
                    while (i <= n && substr(s, i, 1) != "\"") {
                        d = substr(s, i, 1)
                        if (d == "\\") { str = str substr(s, i + 1, 1); i += 2; continue }
                        if (d == "`" || (d == "$" && substr(s, i + 1, 1) == "(")) run = 1
                        str = str d; i++
                    }
                    out = out word(str, run); i++; continue
                }
                out = out c; i++
            }
            printf "%s", out
        }' <<<"$body_free"
}

normalize() {
    # shellcheck disable=SC2016 # the sed expressions are meant to stay literal
    sed -E \
        -e 's/\$\{HOME\}/$HOME/g' \
        -e 's/(\&\&|\|\||\||;|\$\(|[()`{}&]|>)/;/g' \
        -e 's/<<<|<<-?/ /g' \
        -e 's/</ < /g' \
        -e 's#(^|[[:space:];])/[^[:space:];]*/(git|rm)([[:space:]]|;|$)#\1\2\3#g'
}

data=$(words data | tr '\n' ';' | normalize)
flat=$(words flat | tr "\n\"'" ' ' | normalize)

resolve_dir() {
    local base=$1 target=$2
    target=${target/#\~/$HOME}
    target=${target/#\$HOME/$HOME}
    [[ "$target" = /* ]] || target="$base/$target"
    (cd "$target" 2>/dev/null && pwd) || echo "$base"
}

# A `git checkout/switch <branch>` earlier in the same command changes the branch later commits land on.
switched_repo=""
switched_branch=""
branch_of() {
    if [ -n "$switched_repo" ] && [ "$1" = "$switched_repo" ]; then
        echo "$switched_branch"
    else
        git -C "$1" branch --show-current 2>/dev/null
    fi
}

is_protected() { case "$1" in main|master|develop) return 0 ;; esac; return 1; }

protect_branch() {
    local branch
    branch=$(branch_of "$repo")
    is_protected "$branch" && block "$1 directly on '$branch'; create a feature/bugfix branch first"
    return 0
}

check_rm() {
    local recursive=0 dangerous="" endopts=0 t
    for t in "$@"; do
        if [ $endopts -eq 0 ] && [ "$t" = "--" ]; then endopts=1; continue; fi
        if [ $endopts -eq 0 ] && [[ "$t" = --* ]]; then
            [ "$t" = "--recursive" ] && recursive=1
            continue
        fi
        if [ $endopts -eq 0 ] && [[ "$t" = -* ]]; then
            [[ "$t" = *[rR]* ]] && recursive=1
            continue
        fi
        case "$t" in
            / | /\* | \~ | \~/ | \~/\* | \$HOME | \$HOME/ | \$HOME/\* | "$HOME" | "$HOME/" | \* | . | ./ | ./\* | .. | ../) dangerous=$t ;;
        esac
    done
    [ $recursive -eq 1 ] && [ -n "$dangerous" ] && block "recursive rm on $dangerous"
    return 0
}

hooks_override() { [[ "$(tr '[:upper:]' '[:lower:]' <<<"$1")" = *core.hookspath* ]]; }

# Git accepts any unambiguous prefix of a long option (--har for --hard); match from $3 (default 4) characters.
long_opt() {
    local t=${1%%=*}
    [ ${#t} -ge "${3:-4}" ] && [[ "$2" = "$t"* ]]
}

short_opt() {
    local cluster=${1#-} flag=$2 value_flags=$3 c
    while [ -n "$cluster" ]; do
        c=${cluster:0:1}
        [ "$c" = "$flag" ] && return 0
        case "$value_flags" in *"$c"*) return 1 ;; esac
        cluster=${cluster:1}
    done
    return 1
}

check_git() {
    local repo=$dir sub="" t
    while [ $# -gt 0 ]; do
        case "$1" in
            -C) repo=$(resolve_dir "$dir" "${2:-.}"); shift 2 || shift ;;
            -c | --config-env)
                hooks_override "${2:-}" && block "overriding core.hooksPath skips the repository's hooks"
                shift 2 || shift ;;
            -c* | --config-env=*)
                hooks_override "$1" && block "overriding core.hooksPath skips the repository's hooks"
                shift ;;
            -*) shift ;;
            *) sub=$1; shift; break ;;
        esac
    done

    for t in "$@"; do
        long_opt "$t" --no-verify 6 && block "--no-verify skips the repository's hooks"
    done

    case "$sub" in
        config)
            for t in "$@"; do
                hooks_override "$t" && block "changing core.hooksPath skips the repository's hooks"
            done
            ;;
        push)
            local positional=() refspec named_repo=0
            for t in "$@"; do
                case "$t" in
                    --*)
                        if long_opt "$t" --force || long_opt "$t" --force-with-lease || long_opt "$t" --force-if-includes; then
                            block "force-push rewrites shared history"
                        fi
                        if long_opt "$t" --mirror || long_opt "$t" --all || long_opt "$t" --branches; then
                            block "$t pushes every branch, main included"
                        fi
                        [[ "$t" = *=* ]] && long_opt "$t" --repo && named_repo=1 ;;
                    -*) short_opt "$t" f o && block "force-push rewrites shared history" ;;
                    +*) block "a +refspec force-pushes and rewrites shared history" ;;
                    *) positional+=("$t") ;;
                esac
            done
            [ $named_repo -eq 1 ] && positional=(repo ${positional[@]+"${positional[@]}"})
            local current
            current=$(branch_of "$repo")
            if [ ${#positional[@]} -le 1 ]; then
                [[ "$current" = main || "$current" = master ]] &&
                    block "pushing directly to $current; open a pull request instead"
            else
                for refspec in "${positional[@]:1}"; do
                    case "${refspec##*:}" in
                        main | master | refs/heads/main | refs/heads/master) block "pushing directly to main/master; open a pull request instead" ;;
                        HEAD) [[ "$current" = main || "$current" = master ]] &&
                            block "pushing directly to main/master; open a pull request instead" ;;
                    esac
                done
            fi
            ;;
        reset)
            for t in "$@"; do long_opt "$t" --hard && block "git reset --hard discards uncommitted work"; done
            ;;
        clean)
            local force=0 dry=0
            for t in "$@"; do
                case "$t" in
                    --*) long_opt "$t" --force && force=1
                        long_opt "$t" --dry-run && dry=1 ;;
                    -*) short_opt "$t" f e && force=1
                        short_opt "$t" n e && dry=1 ;;
                esac
            done
            [ $force -eq 1 ] && [ $dry -eq 0 ] && block "git clean -f deletes untracked files"
            ;;
        commit)
            local value=0
            for t in "$@"; do
                if [ $value -eq 1 ]; then value=0; continue; fi
                case "$t" in
                    --message | --file | --reuse-message | --reedit-message | --template) value=1 ;;
                    --*) [ $flat_pass -eq 1 ] && [[ "$t" = --message=* || "$t" = --file=* ]] && { message=1; break; } ;;
                    -*) short_opt "$t" n mFCct && block "git commit -n is --no-verify and skips the repository's hooks"
                        if [[ "$t" = *[mFCct]* ]]; then
                            [ $flat_pass -eq 1 ] && [[ "$t" = *[mF]* ]] && { message=1; break; } # the rest is the message
                            value=1
                        fi ;;
                esac
            done
            protect_branch "committing" ;;
        merge)
            local ff_only=0
            for t in "$@"; do
                case "$t" in
                    --abort | --quit) return 0 ;;
                    --ff-only) ff_only=1 ;;
                esac
            done
            [ $ff_only -eq 1 ] || protect_branch "merging" ;;
        cherry-pick | revert | am)
            for t in "$@"; do case "$t" in --abort | --quit | --skip) return 0 ;; esac; done
            protect_branch "running git $sub" ;;
        restore)
            local staged=0 worktree=0 all=0
            for t in "$@"; do
                case "$t" in
                    --staged | -S) staged=1 ;;
                    --worktree | -W) worktree=1 ;;
                    . | ./ | :/ | \*) all=1 ;;
                esac
            done
            { [ $worktree -eq 1 ] || [ $staged -eq 0 ]; } && [ $all -eq 1 ] && block "git restore . discards every uncommitted change"
            ;;
        checkout | switch)
            local last="" files=0
            for t in "$@"; do
                [ "$t" = "--" ] && files=1
                case "$t" in . | ./ | :/) [ "$sub" = checkout ] && block "git checkout . discards every uncommitted change" ;; esac
                if [ $files -eq 0 ]; then
                    case "$t" in
                        --*) if long_opt "$t" --force || { [ "$sub" = switch ] && long_opt "$t" --discard-changes; }; then
                                block "git $sub $t discards every uncommitted change"
                            fi ;;
                        -*) short_opt "$t" f bBcC && block "git $sub $t discards every uncommitted change" ;;
                    esac
                fi
                [[ "$t" = -* ]] || last=$t
            done
            if [ $files -eq 0 ] && [ -n "$last" ]; then
                switched_repo=$repo
                switched_branch=$last
            fi
            ;;
        show | diff | blame | cat-file)
            check_read 0 "$@" ;;
        grep)
            check_read 1 "$@" ;;
    esac
    return 0
}

# A dotenv file holding real secrets: .env or .env.<anything>, except committed templates.
# Sees through backslashes, case (macOS filesystems are case-insensitive), opt=value forms
# (dd if=.env, --file=.env), and globs that could expand to one (.env*, .e*).
is_secret_env() {
    local t=${1//\\/} base prefix
    t=${t##*=}
    t=${t##*:}
    t=${t#@}
    base=$(tr '[:upper:]' '[:lower:]' <<<"${t##*/}")
    case "$base" in
        .env*.example | .env*.sample | .env*.template | .env*.dist) return 1 ;;
        .env | .env.*) return 0 ;;
        *[\*\?\[]*)
            prefix=${base%%[\*\?\[]*}
            [ ${#prefix} -ge 2 ] || return 1
            [[ ".env" == "$prefix"* || "$prefix" == .env* ]] && return 0
            ;;
    esac
    return 1
}

# A command that prints or loads a file's contents. With skip_pattern=1 (grep, sed, awk…)
# the first positional argument is a pattern or program, not a file.
check_read() {
    local skip_pattern=$1 t
    shift
    for t in "$@"; do
        if [ "$skip_pattern" -eq 1 ] && [[ "$t" != -* ]]; then
            skip_pattern=0
            continue
        fi
        is_secret_env "$t" && block "reading $t would expose secrets; ask the user for the values you need"
    done
    return 0
}

# Readers only count in command position: the first word after any VAR=value prefixes, a
# shell keyword, or a wrapper such as sudo, env, eval, xargs, or `bash -c`, anywhere earlier
# in the segment. Elsewhere the word is prose (echo, --body, messages).
at_command_position() {
    local j=$(($1 - 1))
    while [ $j -ge 0 ] && [[ "${toks[$j]}" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; do j=$((j - 1)); done
    [ $j -lt 0 ] && return 0
    case "${toks[$j]}" in
        if | then | else | elif | do | while | until | ! | -c) return 0 ;;
    esac
    for ((j = 0; j < $1; j++)); do
        case "${toks[$j]##*/}" in
            sudo | env | command | exec | eval | time | timeout | nice | nohup | xargs | watch) return 0 ;;
        esac
    done
    return 1
}

# Copying a dotenv file exposes it as surely as printing it; the last argument is the destination.
check_copy() {
    [ $# -gt 1 ] || return 0
    check_read 0 "${@:1:$(($# - 1))}"
}

scan() {
    dir=$cwd
    switched_repo=""
    switched_branch=""
    IFS=';' read -ra segments <<<"$1"
    for segment in ${segments[@]+"${segments[@]}"}; do
        read -ra toks <<<"$segment"
        [ ${#toks[@]} -gt 0 ] || continue
        if [ "${toks[0]}" = "cd" ]; then
            dir=$(resolve_dir "$dir" "${toks[1]:-$HOME}")
            continue
        fi
        for ((i = 0; i < ${#toks[@]}; i++)); do
            case "${toks[$i]}" in
                git)
                    message=0
                    check_git "${toks[@]:$((i + 1))}"
                    [ $message -eq 1 ] && break # the rest of the segment is a commit message
                    ;;
                rm) check_rm "${toks[@]:$((i + 1))}" ;;
                "<") check_read 0 "${toks[@]:$((i + 1)):1}" ;;
                GIT_CONFIG*=*) hooks_override "${toks[$i]}" && block "overriding core.hooksPath skips the repository's hooks" ;;
            esac
            at_command_position "$i" || continue
            case "${toks[$i]##*/}" in
                cat | less | more | head | tail | tac | bat | nl | strings | xxd | hexdump | od | base64 | \
                sort | uniq | cut | paste | tee | dd | jq | yq | diff | cmp | column | fold | rev | source | . | \
                tr | wc | perl | python | python3 | ruby | node | php | curl | open | vi | vim | nvim | nano | emacs | code)
                    check_read 0 "${toks[@]:$((i + 1))}" ;;
                grep | egrep | fgrep | rg | sed | awk)
                    check_read 1 "${toks[@]:$((i + 1))}" ;;
                cp | scp | rsync | ln)
                    check_copy "${toks[@]:$((i + 1))}" ;;
            esac
        done
    done
}

text_only() {
    while [ $# -gt 0 ]; do
        case "$1" in
            if | then | else | elif | do | while | until | !) shift ;;
            *) if [[ "$1" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; then shift; else break; fi ;;
        esac
    done
    [ $# -gt 0 ] || return 0
    case "${1##*/}" in
        echo | printf | grep | egrep | fgrep | rg | ag | ack | gh | cd | ls | cat | head | tail | wc | \
        sort | uniq | cut | tr | less | jq | column | test | "[" | true | :) return 0 ;;
        git)
            shift
            while [ $# -gt 0 ]; do
                case "$1" in
                    -C) shift 2 || return 1 ;;
                    -c* | --config-env* | --exec-path*) return 1 ;;
                    -*) shift ;;
                    commit | tag | log | grep | show | shortlog | notes | stash | merge) return 0 ;;
                    *) return 1 ;;
                esac
            done ;;
    esac
    return 1
}

# The flat pass reads inside quoted strings too, for commands that may run them (bash -c,
# eval, ssh, $(...)). Its message flag lets a -m message end the segment.
flat_pass=0
scan "$data"
run_flat=0
case "$body_free" in *"\$("* |*'`'* | *'<('* | *'>('*) run_flat=1 ;; esac
IFS=';' read -ra segments <<<"$data"
for segment in ${segments[@]+"${segments[@]}"}; do
    read -ra toks <<<"$segment"
    [ ${#toks[@]} -gt 0 ] || continue
    text_only "${toks[@]}" || run_flat=1
done
if [ $run_flat -eq 1 ]; then
    flat_pass=1
    scan "$flat"
fi

exit 0
