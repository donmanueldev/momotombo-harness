#!/bin/bash
# PreToolUse hook for the Bash tool (Claude and Codex, main session and subagents).
# Blocks commands that bypass safeguards or destroy work. Exit 2 = block; stderr goes back to the agent.
# Bash 3.2 compatible: no associative arrays.
set -u

block() {
    echo "Blocked by the harness guard: $1. If it is really intended, ask the user to run it themselves." >&2
    exit 2
}

# shellcheck source=global/hooks/secret-paths.sh
. "$(dirname "$(readlink "$0" || echo "$0")")/secret-paths.sh" || block "secret-paths.sh is missing next to the guard (run harness install)"

command -v jq >/dev/null 2>&1 || block "jq is not installed, so the guard can't read the command (brew install jq)"
input=$(cat)
command=$(jq -r '.tool_input.command // empty' <<<"$input" 2>/dev/null) || block "the hook input is not valid JSON"
cwd=$(jq -r '.cwd // empty' <<<"$input" 2>/dev/null)
[ -n "$command" ] || exit 0
[ -n "$cwd" ] || cwd=$PWD

# Drop heredoc bodies (commit messages, PR bodies, file contents): they are data, not commands,
# unless the line feeds them to a shell or an interpreter. Openers are found the way the shell finds
# them: not inside quotes, comments, or $((...)), but inside $(...). A body whose terminator never
# comes is kept, so a stray `<<` can't hide the commands after it. A body only an interpreter runs
# leaves with a mark on each line, to be checked as code; with an unquoted delimiter the shell runs
# its $(...) first, so that one stays with the commands.
code_mark=$'\001'
split_body=$(awk -v q="'" -v mark="$code_mark" '
    function push(s, p) { st[++sp] = s; par[sp] = p }
    function feeds(line,   n, k, x, w, code) {
        n = split(line, w, /[ \t|;&()<>]+/)
        for (k = 1; k <= n; k++) {
            x = w[k]; gsub("[\"" q "\\\\]", "", x); sub(/.*\//, "", x)
            if (x ~ /^(sh|bash|zsh|dash|ksh|fish|ssh|eval|source|\.|pwsh)$/) return 1
            if (x ~ /^(python[0-9.]*|node|nodejs|deno|bun|php|ruby|perl|lua|osascript)$/) code = 2
        }
        return code + 0
    }
    function opens(line,   n, i, c, nx, top, w, first, k, fed, lit) {
        n = length(line); i = 1; first = nd + 1
        while (i <= n) {
            c = substr(line, i, 1); nx = substr(line, i + 1, 1); top = st[sp]
            if (top == "sq") { if (c == q) sp--; i++; continue }
            if (top == "ansi") { if (c == "\\") i++; else if (c == q) sp--; i++; continue }
            if (c == "\\") { i += 2; continue }
            if (top == "dq") {
                if (c == "\"") sp--
                else if (c == "`") push("bt", 0)
                else if (c == "$" && nx == "(" && substr(line, i + 2, 1) == "(") { push("ar", 2); i += 2 }
                else if (c == "$" && nx == "(") { push("cmd", 0); i++ }
                else if (c == "$" && nx == "{") { push("br", 0); i++ }
                i++; continue
            }
            if (top == "ar") {
                if (c == "(") par[sp]++
                else if (c == ")" && --par[sp] == 0) sp--
                i++; continue
            }
            if (top == "sb") {
                if (c == "[") par[sp]++
                else if (c == "]" && par[sp]-- == 0) sp--
                i++; continue
            }
            if (c == q) { push(i > 1 && substr(line, i - 1, 1) == "$" ? "ansi" : "sq", 0); i++; continue }
            if (c == "\"") { push("dq", 0); i++; continue }
            if (c == "`") { if (top == "bt") sp--; else push("bt", 0); i++; continue }
            if (c == "#" && (i == 1 || substr(line, i - 1, 1) ~ /[ \t;&|()<>]/)) break
            if (c == "$" && nx == "(" && substr(line, i + 2, 1) == "(") { push("ar", 2); i += 3; continue }
            if (c == "(" && nx == "(") { push("ar", 2); i += 2; continue }
            if (c == "$" && nx == "(") { push("cmd", 0); i += 2; continue }
            if (c == "$" && nx == "{") { push("br", 0); i += 2; continue }
            if (c == "$" && nx == "[") { push("sb", 0); i += 2; continue }
            if (c == "(" && top == "cmd") par[sp]++
            else if (c == ")" && top == "cmd") { if (par[sp] > 0) par[sp]--; else sp-- }
            else if (c == "}" && top == "br") sp--
            else if (c == "<" && nx == "<" && top != "br") {
                if (substr(line, i + 2, 1) == "<") { i += 3; continue }
                i += 2
                if (substr(line, i, 1) == "-") i++
                while (i <= n && substr(line, i, 1) ~ /[ \t]/) i++
                w = ""; lit = 0
                while (i <= n) {
                    c = substr(line, i, 1)
                    if (c ~ /[ \t;&|<>()]/) break
                    if (c == q || c == "\"" || c == "\\") lit = 1
                    if (c == q || c == "\"") {
                        i++
                        while (i <= n && substr(line, i, 1) != c) { w = w substr(line, i, 1); i++ }
                        i++; continue
                    }
                    if (c == "\\") { w = w substr(line, i + 1, 1); i += 2; continue }
                    w = w c; i++
                }
                if (w != "") { delim[++nd] = w; literal[nd] = lit }
                continue
            }
            i++
        }
        if (nd >= first && (fed = feeds(line))) for (k = first; k <= nd; k++) keep[k] = fed
    }
    nd > cur {
        t = $0; gsub(/^[ \t]+|[ \t]+$/, "", t)
        if (keep[cur + 1] == 1) print; else { held = held $0 "\n"; code = code mark $0 "\n" }
        if (t == delim[cur + 1]) {
            cur++
            if (keep[cur] == 2) printf "%s", (literal[cur] || held !~ /\$\(|`/) ? code : held
            held = code = ""
        }
        next
    }
    { print; opens($0) }
    END { if (nd > cur) printf "%s", held }' <<<"$command")
body_free=$split_body
code_body=""
if [[ "$split_body" == *"$code_mark"* ]]; then
    body_free=$(grep -v "^$code_mark" <<<"$split_body")
    code_body=$(sed -n "s/^$code_mark//p" <<<"$split_body")
fi

# Resolve quoting left to right, drop backslash escapes and comments. In flat mode every quoted
# string is inlined. In data mode a quoted string stays one placeholder word (Q), so a message
# can't split a command in two or pass for one, unless it is a single plain word ("git", '.env').
# An empty string inside a word adds nothing (.e""nv is .env); on its own it is still a word.
words() {
    awk -v mode="$1" -v q="'" '
        function runs(s,   k, ch, a, b) {
            for (k = 1; k <= length(s); k++) {
                ch = substr(s, k, 1)
                if (!a && (ch == "`" || (ch == "$" && substr(s, k + 1, 1) == "("))) a = k
                else if (a && (ch == ")" || ch == "`")) b = k
            }
            return substr(s, a, (b ? b : length(s)) - a + 1) "Q"
        }
        function word(s, run, alone) {
            if (s == "") return (alone && mode == "data") ? "Q" : ""
            if (mode == "flat" || s !~ /[ \t\n;|&<>()`]/) return s
            if (run) return runs(s)
            return "Q"
        }
        function edge(k) { return k < 1 || k > n || substr(s, k, 1) ~ /[ \t\n;|&()<>]/ }
        { s = s (NR > 1 ? "\n" : "") $0 }
        END {
            n = length(s); i = 1
            while (i <= n) {
                c = substr(s, i, 1)
                if (c == "\\") {
                    d = substr(s, i + 1, 1)
                    # A route group in a path (app/\(tabs\)/x) keeps its parentheses as marks that
                    # resolve_dir turns back. Elsewhere they stay: eval could run what they hold.
                    if (d == "(" && substr(s, i - 1, 1) == "/") { group = 1; d = "\002" }
                    else if (d == ")" && group) { group = 0; d = "\003" }
                    out = out d; i += 2; continue
                }
                if (c == "#" && (i == 1 || substr(s, i - 1, 1) ~ /[ \t\n;&|()<>]/)) {
                    while (i <= n && substr(s, i, 1) != "\n") i++
                    continue
                }
                if (c == q || (c == "$" && substr(s, i + 1, 1) == q)) {
                    start = i; ansi = (c == "$"); i += ansi + 1; str = ""
                    while (i <= n && substr(s, i, 1) != q) {
                        if (ansi && substr(s, i, 1) == "\\") { str = str substr(s, i, 2); i += 2; continue }
                        str = str substr(s, i, 1); i++
                    }
                    out = out word(str, 0, edge(start - 1) && edge(i + 1)); i++; continue
                }
                if (c == "\"") {
                    start = i; i++; str = ""; run = 0
                    while (i <= n && substr(s, i, 1) != "\"") {
                        d = substr(s, i, 1)
                        if (d == "\\") { str = str substr(s, i + 1, 1); i += 2; continue }
                        if (d == "`" || (d == "$" && substr(s, i + 1, 1) == "(")) run = 1
                        str = str d; i++
                    }
                    out = out word(str, run, edge(start - 1) && edge(i + 1)); i++; continue
                }
                out = out c; i++
            }
            printf "%s", out
        }' <<<"$2"
}

normalize() {
    # shellcheck disable=SC2016 # the sed expressions are meant to stay literal
    sed -E \
        -e 's/\$\{?IFS\}?/ /g' \
        -e 's/\$\{HOME\}/$HOME/g' \
        -e 's/\$\{PWD\}|\$PWD|\$\(pwd( -[LP])?\)|`pwd( -[LP])?`/./g' \
        -e 's/(^|[[:space:];])[0-9]+([<>])/\1\2/g' \
        -e 's/[<>]+&[[:space:]]*[0-9-]+/ /g' \
        -e 's/&>+|>+[&|]/>/g' \
        -e 's/<<<|<<-?[[:space:]]*[^[:space:];|&<>()]*/ /g' \
        -e 's/(\&\&|\|\||\||;|\$\(|[()`&])/;/g' \
        -e 's/(^|[[:space:];])[{}]([[:space:];]|$)/\1;\2/g' \
        -e 's/(^|[[:space:];])[{}]([[:space:];]|$)/\1;\2/g' \
        -e 's/</ < /g' \
        -e 's/>+/ > /g' \
        -e 's#(^|[[:space:];])[/~$.][^[:space:];]*/(git|rm)([[:space:]]|;|$)#\1\2\3#g'
}

data_words=$(words data "$body_free")
flat_words=$(words flat "$body_free")
data=$(tr '\n' ';' <<<"$data_words" | normalize)
flat=$(tr "\n\"'" ' ' <<<"$flat_words" | normalize)
code_words=""
code_flat=""
if [ -n "$code_body" ]; then
    code_words=$(words flat "$code_body")
    code_flat=$(tr "\n\"'" ' ' <<<"$code_words" | normalize)
fi

# Sets absolute to target as seen from base, the way cd's logical paths work, without forking: the
# guard runs before every command.
absolute_path() {
    local base=$1 target=$2 part out=""
    local parts=()
    target=${target/#\~/$HOME}
    target=${target/#\$HOME/$HOME}
    target=${target//$'\002'/(}
    target=${target//$'\003'/)}
    [[ "$target" = /* ]] || target="$base/$target"
    IFS=/ read -ra parts <<<"$target"
    for part in ${parts[@]+"${parts[@]}"}; do
        case "$part" in
            "" | .) ;;
            ..) out=${out%/*} ;;
            *) out="$out/$part" ;;
        esac
    done
    absolute=${out:-/}
}

# Sets resolved to the directory a cd (or git -C) into target lands in.
resolve_dir() {
    absolute_path "$1" "$2"
    [ -n "$new_worktree" ] && [[ "$absolute/" == "$new_worktree"/* ]] && { resolved=$absolute; return; }
    [ -f "$absolute" ] && absolute=${absolute%/*}
    if [ -d "$absolute" ]; then resolved=$absolute; else resolved=$1; fi
}

repo_root() { git -C "$1" rev-parse --show-toplevel 2>/dev/null || echo "$1"; }

# A `git checkout/switch <branch>` earlier in the same command changes the branch later commits land on.
# A worktree added earlier in it doesn't exist yet, so its directory and branch are remembered.
branch_of() {
    if [ -n "$new_worktree" ] && [[ "$1/" == "$new_worktree"/* ]]; then
        echo "$new_worktree_branch"
    elif [ -n "$switched_repo" ] && [ "$(repo_root "$1")" = "$switched_repo" ]; then
        echo "$switched_branch"
    else
        git -C "$1" branch --show-current 2>/dev/null
    fi
}

# main never takes local commits or merges. develop takes them, but nothing pushes to it, rewrites it,
# or deletes it.
is_main() { case "${1#refs/heads/}" in main | master) return 0 ;; esac; return 1; }
is_protected() { is_main "$1" || [ "${1#refs/heads/}" = develop ]; }

# Sets cur to the branch a git command lands on, checking the repository and any --git-dir,
# --work-tree, or GIT_DIR one; succeeds when either passes the test ($1, default is_protected).
on_protected() {
    local r
    cur=""
    for r in "$repo" ${alt:+"$alt"}; do
        cur=$(branch_of "$r")
        "${1:-is_protected}" "$cur" && return 0
    done
    return 1
}

protect_main() {
    on_protected is_main && block "$1 directly on '$cur'; create a feature/bugfix branch first"
    return 0
}

# In the same command as the clean: what splits, expands, or hides an argument from this parser.
clean_hides_re=$'clean([^;&|\n]|>&|&>|>\\|)*([(`\\\\]|<<<|\\$\')'
plain_path_re='^(~/)?[[:alnum:]_./@+%,=-]+$'
lower() { tr '[:upper:]' '[:lower:]' <<<"$1"; }

# git clean -f may delete one named path inside the repository, never the whole tree or a path the
# guard can't resolve.
check_clean() {
    local t root force=0 dry=0 value=0 endopts=0
    local paths=()
    for t in "$@"; do
        if [ $value -eq 1 ]; then value=0; continue; fi
        if [ $endopts -eq 1 ]; then paths+=("$t"); continue; fi
        case "$t" in
            --) endopts=1 ;;
            --*) long_opt "$t" --force 3 && force=$((force + 1))
                long_opt "$t" --dry-run 3 && dry=1
                [[ "$t" != *=* ]] && long_opt "$t" --exclude 3 && value=1 ;;
            -*) short_opt "$t" f e && force=$((force + 1))
                [[ "${t%%e*}" == *f*f* ]] && force=2
                short_opt "$t" n e && dry=1
                [[ "$t" == *e* && -z "${t#*e}" ]] && value=1 ;;
            *) paths+=("$t") ;;
        esac
    done
    [ $force -gt 0 ] && [ $dry -eq 0 ] || return 0
    [ $force -eq 1 ] || block "git clean -ff also deletes nested repositories and worktrees"
    if [ ${#paths[@]} -eq 0 ] || [ "${xargs_seen:-0}" -eq 1 ] || [ -n "$alt" ]; then
        block "git clean -f without a path deletes every untracked file; name the path to clean"
    fi
    if [[ ! "$command" =~ clean[[:space:]] || "$command" =~ $clean_hides_re ]]; then
        block "git clean -f with a substitution, a here-string, parentheses, or escapes hides what it deletes; name the path plainly"
    fi
    root=$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null) || root=""
    for t in "${paths[@]}"; do
        [[ "$t" != Q && "$t" =~ $plain_path_re ]] ||
            block "git clean -f only takes plain literal paths (no spaces, globs, or variables)"
        while [[ "$t" == */ ]]; do t=${t%/}; done
        # Judged by name, not only by where it resolves: a cd in a subshell can leave $dir wrong.
        case "/$t" in
            */. | */.. | /) block "git clean -f needs the name of the path to clean, not . or .." ;;
            */../*) [ "$(lower "${t##*/}")" != "$(lower "${root##*/}")" ] || block "git clean -f on $t can be the repository itself" ;;
        esac
        absolute_path "$repo" "$t"
        # git prints the physical root; the working directory may reach it through a symlink.
        t=${absolute##*/}
        absolute=$(cd "${absolute%/*}/" 2>/dev/null && pwd -P)/$t
        [ -n "$root" ] && [[ "$absolute" == "$root"/?* ]] ||
            block "git clean -f only takes a path inside the repository, not the repository itself"
    done
    return 0
}

# The root, home, the working directory, one of its parents, or a glob over everything in one.
dangerous_target() {
    local t=$1 rest abs here
    case "$t" in
        \~ | \~/*) t=$HOME${t#\~} ;;
        \$HOME | \$HOME/*) t=$HOME${t#\$HOME} ;;
    esac
    rest=$t
    { [ "$t" = "$HOME" ] || [[ "$t" == "$HOME"/* ]]; } && rest=${t#"$HOME"}
    [ -z "${rest//[.\/\*\?\[\]\!\^]/}" ] && return 0
    if [[ "$t" == /* ]]; then
        rest=${t%/}
        [[ "${rest#/}" != */* ]] && return 0
        [[ "$HOME" == "$rest"/* ]] && return 0
    fi
    case "$t" in
        /* | .. | ../* | */.. | */../*) ;;
        *) [ -L "$dir/${t%/}" ] || return 1 ;;
    esac
    abs=$(cd "$dir" 2>/dev/null && cd -- "$t" 2>/dev/null && pwd -P) || return 1
    here=$(cd "$dir" 2>/dev/null && pwd -P) || return 1
    [ "$abs" = / ] || [ "$abs" = "$here" ] || [[ "$here" == "$abs"/* ]]
}

check_rm() {
    local recursive=0 endopts=0 t
    local targets=()
    for t in "$@"; do
        if [ $endopts -eq 0 ]; then
            case "$t" in
                --) endopts=1; continue ;;
                --recursive) recursive=1; continue ;;
                --*) continue ;;
                -*) [[ "$t" = *[rR]* ]] && recursive=1; continue ;;
            esac
        fi
        targets+=("$t")
    done
    [ $recursive -eq 1 ] || return 0
    for t in ${targets[@]+"${targets[@]}"}; do
        dangerous_target "$t" && block "recursive rm on $t"
    done
    return 0
}

check_find() {
    local t want="" phase=opts deletes=0 filtered=0 widened=0 runs=0 secret=0
    local roots=()
    for t in "$@"; do
        if [ -n "$want" ]; then
            case "$want" in
                root) roots+=("$t") ;;
                exec) runs=1; case "${t##*/}" in rm | rmdir | unlink | shred | srm) deletes=1 ;; esac ;;
                name) [[ "$t" == *[A-Za-z0-9]* ]] && filtered=1
                    is_secret_env "$t" && secret=1 ;;
            esac
            want=""; continue
        fi
        if [ $phase = opts ]; then
            case "$t" in
                -H | -L | -P | -E | -X | -d | -s | -x) continue ;;
                -f) want=root; continue ;;
                *) phase=roots ;;
            esac
        fi
        if [ $phase = roots ]; then
            case "$t" in -* | \( | \! ) phase="expr" ;; *) roots+=("$t"); continue ;; esac
        fi
        case "$t" in
            -delete) deletes=1 ;;
            -exec | -execdir | -ok | -okdir) want="exec" ;;
            -name | -iname | -path | -ipath | -wholename | -iwholename | -regex | -iregex | -lname | -ilname) want=name ;;
            -o | -or | -not | \! | ,) widened=1 ;;
        esac
    done
    [ $runs -eq 1 ] && [ $secret -eq 1 ] && secret_block "the dotenv files find matches"
    if [ $deletes -eq 1 ] && { [ $filtered -eq 0 ] || [ $widened -eq 1 ]; }; then
        [ ${#roots[@]} -gt 0 ] || roots=(.)
        for t in "${roots[@]}"; do
            dangerous_target "$t" && block "find $t with -delete or -exec rm deletes everything under it"
        done
    fi
    return 0
}

hooks_override() {
    local r=1
    shopt -s nocasematch
    [[ "$1" == *core.hookspath* ]] && r=0
    shopt -u nocasematch
    return $r
}

defines_alias() {
    local r=1
    shopt -s nocasematch
    [[ "$1" == *alias.* ]] && r=0
    shopt -u nocasematch
    return $r
}

config_override() {
    hooks_override "$1" && block "overriding core.hooksPath skips the repository's hooks"
    defines_alias "$1" && block "a git alias defined on the command line hides the command it runs"
    return 0
}

# Only an explicit read counts: `git config <key>` writes once a value follows, and $(...), 2>&1, or
# xargs can hide that value from this parser. Options that take a value could swallow the read flag.
config_reads() {
    [ "${1:-}" = get ] && return 0
    while [ $# -gt 0 ]; do
        case "$1" in
            --get | --get-all | --get-regexp) return 0 ;;
            --local | --global | --system | --worktree | --show-origin | --show-scope | --name-only | --null | -z) shift ;;
            *) return 1 ;;
        esac
    done
    return 1
}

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
    local git_at=$1
    shift
    local repo=$dir alt=$alt_repo sub="" t n0=$#
    while [ $# -gt 0 ]; do
        case "$1" in
            -C) resolve_dir "$repo" "${2:-.}"; repo=$resolved; shift 2 || shift ;;
            --git-dir | --work-tree) resolve_dir "$repo" "${2:-.}"; alt=$resolved; shift 2 || shift ;;
            --git-dir=* | --work-tree=*) resolve_dir "$repo" "${1#*=}"; alt=$resolved; shift ;;
            -c | --config-env) config_override "${2:-}"; shift 2 || shift ;;
            -c* | --config-env=*) config_override "$1"; shift ;;
            --namespace | --super-prefix | --attr-source) shift 2 || shift ;;
            -*) shift ;;
            *) sub=$1; shift; break ;;
        esac
    done
    git_sub_at=$((git_at + n0 - $#))

    case "$sub" in
        \$*) block "a git subcommand taken from a variable ($sub) hides what runs" ;;
        *[\*\?\[]*) block "a glob in the git subcommand ($sub) hides what runs" ;;
    esac

    for t in "$@"; do
        long_opt "$t" --no-verify 6 && block "--no-verify skips the repository's hooks"
    done
    if [ -n "$skip_hooks_env" ]; then
        case "$sub" in
            commit | push | merge | pull | rebase | am | cherry-pick | revert) block "$skip_hooks_env=... skips the repository's hooks" ;;
        esac
    fi

    case "$sub" in
        config)
            local reads=0
            for t in "$@"; do
                case "$t" in
                    --get | --get-all | --get-regexp | --get-urlmatch | -l | --list | --unset | --unset-all | get | list | unset) reads=1 ;;
                esac
            done
            for t in "$@"; do
                hooks_override "$t" && ! config_reads "$@" && block "changing core.hooksPath skips the repository's hooks (to read it: git config --get core.hooksPath)"
                [ $reads -eq 0 ] && defines_alias "$t" && block "a git alias hides the command it runs from the guard"
            done
            ;;
        push)
            local positional=() refspec named_repo=0 dst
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
            if [ ${#positional[@]} -le 1 ]; then
                on_protected && block "pushing directly to $cur; open a pull request instead"
            else
                for refspec in "${positional[@]:1}"; do
                    dst=${refspec##*:}
                    case "$dst" in
                        "" | *\**) block "pushing $refspec can update protected branches; push one feature branch instead" ;;
                        HEAD* | @*) on_protected && block "pushing directly to $cur; open a pull request instead" ;;
                        *\$*) block "a refspec named by a variable ($refspec) hides where it pushes" ;;
                    esac
                    is_protected "$dst" && block "pushing directly to ${dst#refs/heads/}; open a pull request instead"
                done
            fi
            ;;
        filter-branch | filter-repo) block "git $sub rewrites history" ;;
        reset)
            for t in "$@"; do long_opt "$t" --hard && block "git reset --hard discards uncommitted work"; done
            ;;
        clean)
            check_clean "$@" ;;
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
            protect_main "committing" ;;
        merge)
            local ff_only=0
            for t in "$@"; do
                case "$t" in
                    --abort | --quit) return 0 ;;
                    --ff-only) ff_only=1 ;;
                esac
            done
            [ $ff_only -eq 1 ] || protect_main "merging" ;;
        cherry-pick | revert | am)
            for t in "$@"; do case "$t" in --abort | --quit | --skip) return 0 ;; esac; done
            protect_main "running git $sub" ;;
        pull)
            on_protected is_main || return 0
            local value=0 n=0
            for t in "$@"; do
                if [ $value -eq 1 ]; then value=0; continue; fi
                case "$t" in
                    -s | -X | --strategy | --strategy-option | --depth | --deepen | --shallow-since | --shallow-exclude | \
                    --upload-pack | -o | --server-option | --negotiation-tip | -j | --jobs) value=1 ;;
                    -*) ;;
                    *) n=$((n + 1))
                        [ $n -gt 1 ] && [ "${t##*:}" != "$cur" ] &&
                            block "pulling $t into '$cur' merges another branch into a protected one; open a pull request instead" ;;
                esac
            done
            ;;
        rebase)
            local value=0 n=0
            for t in "$@"; do
                case "$t" in --abort | --quit | --continue | --skip | --edit-todo | --show-current-patch) return 0 ;; esac
            done
            on_protected && block "rebasing '$cur' rewrites a protected branch; rebase a feature branch instead"
            for t in "$@"; do
                if [ $value -eq 1 ]; then value=0; continue; fi
                case "$t" in
                    --onto | -s | -X | --strategy | --strategy-option | -x | --exec | -C | --whitespace) value=1 ;;
                    -*) ;;
                    *) n=$((n + 1))
                        [ $n -eq 2 ] && is_protected "$t" && block "git rebase $t rewrites a protected branch" ;;
                esac
            done
            ;;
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
            local new="" want="" flag="" track=0 endopts=0 files=0 r=${alt:-$repo}
            local pos=()
            for t in "$@"; do
                if [ -n "$want" ]; then
                    new=${t#refs/heads/}
                    [ "$want" = force ] && is_protected "$new" && block "git $sub $flag $t resets the protected branch $new"
                    want=""; continue
                fi
                case "$t" in . | ./ | :/) [ "$sub" = checkout ] && block "git checkout . discards every uncommitted change" ;; esac
                if [ $endopts -eq 1 ]; then
                    if [ "$sub" = switch ]; then pos+=("$t"); else files=1; fi
                    continue
                fi
                [ "$t" = "--" ] && { endopts=1; continue; }
                case "$t" in
                    -b | -c | --orphan | --create) want=new; flag=$t ;;
                    -B | -C | --force-create) want=force; flag=$t ;;
                    -t | --track | --track=*) track=1 ;;
                    --*) if long_opt "$t" --force || { [ "$sub" = switch ] && long_opt "$t" --discard-changes; }; then
                            block "git $sub $t discards every uncommitted change"
                        fi ;;
                    -) pos+=("$t") ;;
                    -*) short_opt "$t" f bBcC && block "git $sub $t discards every uncommitted change"
                        case "$t" in *[BC]) want=force; flag=$t ;; *[bc]) want=new; flag=$t ;; esac
                        case "$t" in *t*) track=1 ;; esac ;;
                    *) pos+=("$t") ;;
                esac
            done
            if [ -z "$new" ] && [ $files -eq 0 ] && [ ${#pos[@]} -eq 1 ]; then
                t=${pos[0]}
                [ "$t" = "-" ] && t=$(git -C "$r" rev-parse --abbrev-ref '@{-1}' 2>/dev/null)
                [ $track -eq 1 ] && t=${t#*/}
                if [ -n "$t" ] && { is_protected "$t" || git -C "$r" rev-parse -q --verify "refs/heads/$t" >/dev/null 2>&1; }; then
                    new=$t
                fi
            fi
            if [ -n "$new" ]; then
                switched_repo=$(repo_root "$r")
                switched_branch=$new
            fi
            ;;
        worktree)
            [ "${1:-}" = add ] || return 0
            shift
            local pos=() want="" new="" detach=0
            for t in "$@"; do
                if [ -n "$want" ]; then
                    [ "$want" = new ] && new=$t
                    want=""; continue
                fi
                case "$t" in
                    -b | -B) want=new ;;
                    --reason) want=skip ;;
                    -d | --detach) detach=1 ;;
                    -*) ;;
                    *) pos+=("$t") ;;
                esac
            done
            [ ${#pos[@]} -gt 0 ] || return 0
            absolute_path "$repo" "${pos[0]}"
            new_worktree=$absolute
            [ -n "$new" ] || new=${pos[1]:-${absolute##*/}}
            [ $detach -eq 1 ] || new_worktree_branch=${new#refs/heads/}
            ;;
        symbolic-ref)
            local pos=()
            for t in "$@"; do [[ "$t" == -* ]] || pos+=("$t"); done
            if [ ${#pos[@]} -ge 2 ] && [ "${pos[0]}" = HEAD ]; then
                switched_repo=$(repo_root "${alt:-$repo}")
                switched_branch=${pos[1]#refs/heads/}
            fi
            ;;
        branch)
            local modify="" pos=()
            for t in "$@"; do
                case "$t" in
                    -c | --copy) [ -n "$modify" ] || modify=copy ;;
                    --*) if long_opt "$t" --force || long_opt "$t" --delete || long_opt "$t" --move; then modify=any; fi ;;
                    -*) case "$t" in
                            *[fDdmMC]*) modify=any ;;
                            *c*) [ -n "$modify" ] || modify=copy ;;
                        esac ;;
                    *) pos+=("$t") ;;
                esac
            done
            [ -n "$modify" ] && [ ${#pos[@]} -gt 0 ] || return 0
            [ "$modify" = copy ] && pos=("${pos[$((${#pos[@]} - 1))]}")
            for t in "${pos[@]}"; do
                is_protected "$t" && block "git branch $modify on $t moves or deletes a protected branch"
            done
            ;;
        update-ref)
            for t in "$@"; do
                case "$t" in
                    --stdin) block "git update-ref --stdin can move any branch, protected ones included" ;;
                    refs/heads/main | refs/heads/master | refs/heads/develop) block "git update-ref moves the protected branch $t" ;;
                    HEAD | @) on_protected && block "git update-ref $t moves the protected branch '$cur'" ;;
                esac
            done
            ;;
        read-tree)
            local update=0 reset=0
            for t in "$@"; do case "$t" in -u) update=1 ;; --reset) reset=1 ;; esac; done
            [ $update -eq 1 ] && [ $reset -eq 1 ] && block "git read-tree -u --reset discards every uncommitted change"
            ;;
        checkout-index)
            for t in "$@"; do
                case "$t" in
                    --*) long_opt "$t" --force && block "git checkout-index --force overwrites uncommitted changes" ;;
                    -*) short_opt "$t" f "" && block "git checkout-index -f overwrites uncommitted changes" ;;
                esac
            done
            ;;
        rm)
            for t in "$@"; do [ "$t" = --cached ] && return 0; done
            check_rm "$@" ;;
        show | diff | blame | cat-file | hash-object | add)
            check_read 0 "$@" ;;
        grep)
            check_read 1 "$@" ;;
    esac
    return 0
}

secret_block() { block "reading $1 would expose secrets; ask the user for the values you need"; }

# A command given a dotenv file. With skip_pattern=1 (grep, sed, awk…) the first positional argument
# is a pattern or program, unless -e or -f gave one. Option values that only filter files out
# (--exclude, a negated rg glob) or hand them to a tool unread (--env-file) don't count.
check_read() {
    local skip_pattern=$1 t value=""
    shift
    for t in "$@"; do
        if [ -n "$value" ]; then
            case "$value" in
                skip | pattern) ;;
                *) [[ "$t" == \!* ]] || { is_secret_env "$t" && secret_block "$t"; } ;;
            esac
            value=""; continue
        fi
        case "$t" in
            --exclude | --exclude-dir | --exclude-from | --env-file) value=skip; continue ;;
            --exclude=* | --exclude-dir=* | --exclude-from=* | --env-file=* | --glob=\!* | --iglob=\!*) continue ;;
            -g | --glob | --iglob) value=glob; continue ;;
        esac
        if [ "$skip_pattern" -eq 1 ]; then
            case "$t" in
                -e | --regexp | --expression) skip_pattern=0; value=pattern; continue ;;
                -f | --file) skip_pattern=0; value="file"; continue ;;
                --regexp=* | --expression=* | --file=*) skip_pattern=0 ;;
                -*) ;;
                *) skip_pattern=0; continue ;;
            esac
        fi
        is_secret_env "$t" && secret_block "$t"
    done
    return 0
}

# Copying or moving a dotenv file exposes it as surely as printing it; the last argument is the destination.
check_copy() {
    local t
    for t in "$@"; do
        case "$t" in -t | --target-directory | --target-directory=*) check_read 0 "$@"; return ;; esac
    done
    [ $# -gt 1 ] || return 0
    check_read 0 "${@:1:$(($# - 1))}"
}

# Code an interpreter runs from -c/-e/-r or from stdin is checked token by token at the end.
inline_code() {
    local t
    for t in "$@"; do
        case "$t" in
            --eval | --eval=* | --print | --print=* | --command | -) interp_code=1; return ;;
            --*) ;;
            -*) [[ "$t" == *[ceErRpB]* ]] && { interp_code=1; return; } ;;
            *) return ;;
        esac
    done
    interp_code=1
    stdin_shell=1
}

check_assignment() {
    local name=${1%%=*} value=${1#*=}
    [ $flat_pass -eq 1 ] && [ "$2" -eq 1 ] && [ $stdin_pass -eq 0 ] && return 0
    case "${name%+}" in
        GIT_DIR | GIT_WORK_TREE) resolve_dir "$dir" "$value"; alt_repo=$resolved ;;
        HUSKY | LEFTHOOK) case "$value" in 0 | false) skip_hooks_env=${name%+} ;; esac ;;
        HUSKY_SKIP_HOOKS | SKIP | LEFTHOOK_EXCLUDE | SKIP_SIMPLE_GIT_HOOKS | OVERCOMMIT_DISABLE)
            [ -n "$value" ] && skip_hooks_env=${name%+} ;;
    esac
    is_secret_env "$value" && secret_block "$value (through the variable ${name%+})"
    return 0
}

assign_re='^[A-Za-z_][A-Za-z0-9_]*(\[[^]]*\])?\+?='

skip_opts() {
    while [ "$j" -lt "$n" ] && [[ "${toks[$j]}" == -* ]]; do
        case " $1 " in
            *" ${toks[$j]} "*) j=$((j + 2)) ;;
            *) j=$((j + 1)) ;;
        esac
    done
}

# Fills cmds with the index of each command word in toks: after assignments, keywords, and wrappers
# such as sudo, env, xargs, eval, or bash -c. direct says whether no wrapper came before it.
find_commands() {
    local w d=1 c
    j=0
    xargs_seen=0
    n=${#toks[@]}
    cmds=()
    direct=()
    while [ "$j" -lt "$n" ]; do
        w=${toks[$j]}
        if [[ "$w" =~ $assign_re ]]; then
            check_assignment "$w" "$d"
            j=$((j + 1)); continue
        fi
        case "$w" in
            if | then | else | elif | do | while | until | ! | "{" | "}") j=$((j + 1)); continue ;;
            time | nohup | exec | command | builtin | noglob | caffeinate | unbuffer | chronic) d=0; j=$((j + 1)); continue ;;
        esac
        cmds+=("$j")
        direct+=("$d")
        j=$((j + 1))
        case "${w##*/}" in
            sudo | doas) d=0; skip_opts "-u -g -C -h -p -U -r -t -T -D --user --group" ;;
            env) d=0; skip_opts "-u -C -P --unset --chdir" ;;
            nice) d=0; skip_opts "-n" ;;
            ionice) d=0; skip_opts "-c -n -p" ;;
            stdbuf) d=0; skip_opts "-i -o -e" ;;
            xargs) d=0; xargs_seen=1; skip_opts "-I -L -n -P -s -d -E -a -J -R -S" ;;
            watch) d=0; skip_opts "-n" ;;
            timeout | gtimeout) d=0; skip_opts "-s -k --signal --kill-after"; j=$((j + 1)) ;;
            eval) d=0 ;;
            sh | bash | zsh | dash | ksh | fish)
                d=0
                c=0
                while [ "$j" -lt "$n" ] && [[ "${toks[$j]}" == [-+]* ]]; do
                    case "${toks[$j]}" in
                        -o | +o | -O | +O) j=$((j + 2)); continue ;;
                        --*) ;;
                        -*c*) c=1 ;;
                    esac
                    j=$((j + 1))
                done
                if [ $c -eq 1 ]; then
                    [ "$j" -lt "$n" ] || stdin_shell=1
                    continue
                fi
                [ "$j" -lt "$n" ] || stdin_shell=1
                break ;;
            *) break ;;
        esac
    done
}

check_command() {
    local cmd=${toks[$1]} name a lenient=0
    local args=("${toks[@]:$(($1 + 1))}")
    name=${cmd##*/}
    [ $flat_pass -eq 1 ] && [ "$2" -eq 1 ] && [ $stdin_pass -eq 0 ] && lenient=1
    case "$name" in
        cd) resolve_dir "$dir" "${args[0]:-$HOME}"; dir=$resolved; return ;;
        pushd) dirs+=("$dir"); resolve_dir "$dir" "${args[0]:-$HOME}"; dir=$resolved; return ;;
        popd)
            if [ ${#dirs[@]} -gt 0 ]; then
                dir=${dirs[$((${#dirs[@]} - 1))]}
                unset "dirs[$((${#dirs[@]} - 1))]"
            fi
            return ;;
        find) check_find ${args[@]+"${args[@]}"}; return ;;
        export | declare | typeset | local | readonly)
            for a in ${args[@]+"${args[@]}"}; do
                [[ "$a" =~ $assign_re ]] && check_assignment "$a" "$2"
            done
            return ;;
    esac
    if [ $lenient -eq 1 ]; then
        case "$name" in
            cat | less | more | head | tail | tac | bat | nl | strings | xxd | hexdump | od | base64 | \
            sort | uniq | cut | paste | dd | jq | yq | diff | cmp | column | fold | rev | source | . | \
            tr | wc | perl | python | python3 | ruby | node | php | curl | wget | open | vi | vim | nvim | nano | emacs | code | \
            zip | tar | gzip | bzip2 | xz | zstd | openssl | fmt | pr | expand | split | comm | join | iconv | gpg)
                check_read 0 ${args[@]+"${args[@]}"} ;;
            cp | scp | rsync | ln | mv | install)
                check_copy ${args[@]+"${args[@]}"} ;;
        esac
        return
    fi
    if [ $code_pass -eq 0 ]; then
        case "$cmd" in
            \$HOME/* | \[ | \[\[) ;;
            \$*) block "running a command named by a variable ($cmd) hides what runs" ;;
            *[\*\?\[]*) block "a glob in the command word ($cmd) hides what runs" ;;
        esac
    fi
    if [ "${xargs_seen:-0}" -eq 1 ] && { [ $flat_pass -eq 0 ] || [ $stdin_pass -eq 1 ]; }; then
        case "$name" in
            rm) for a in ${args[@]+"${args[@]}"}; do { [[ "$a" == --recursive ]] || { [[ "$a" == -[!-]* ]] && [[ "$a" == *[rR]* ]]; }; } && block "xargs rm -r deletes paths the guard can't see"; done ;;
            ls | echo | printf | grep | egrep | fgrep | rg | wc | test | stat | file | touch | chmod | mkdir | git | \
            xargs | sudo | env | nice | timeout | sh | bash | zsh | dash) ;;
            *) [[ "$flat" == *env* ]] && block "xargs $name over a list that mentions env files can read secrets" ;;
        esac
    fi
    case "$name" in
        python* | node | nodejs | deno | bun | php | ruby | perl | lua | osascript) inline_code ${args[@]+"${args[@]}"} ;;
    esac
    case "$name" in
        ls | test | \[ | \[\[ | stat | touch | rm | rmdir | unlink | chmod | chown | chgrp | mkdir | file | echo | printf | \
        tee | true | false | : | which | type | git | unset | du | realpath | basename | dirname | sleep | kill | wait | \
        exit | return | set | shopt | trap | sudo | doas | env | nice | ionice | stdbuf | xargs | watch | timeout | gtimeout | eval) ;;
        grep | egrep | fgrep | zgrep | rg | ag | ack | ugrep | sed | gsed | awk | gawk | mawk)
            check_read 1 ${args[@]+"${args[@]}"} ;;
        cp | scp | rsync | ln | mv | install)
            check_copy ${args[@]+"${args[@]}"} ;;
        *) check_read 0 ${args[@]+"${args[@]}"} ;;
    esac
}

# Redirections leave the words around them: an input file is read, an output file only written.
strip_redirects() {
    local t want="" kept=()
    for t in ${toks[@]+"${toks[@]}"}; do
        if [ -n "$want" ]; then
            [ "$want" = "<" ] && check_read 0 "$t"
            want=""
            continue
        fi
        case "$t" in ">" | "<") want=$t; continue ;; esac
        kept+=("$t")
    done
    toks=(${kept[@]+"${kept[@]}"})
}

scan() {
    local i k
    dir=$cwd
    dirs=()
    alt_repo=""
    skip_hooks_env=""
    switched_repo=""
    switched_branch=""
    new_worktree=""
    new_worktree_branch=""
    IFS=';' read -ra segments <<<"$1"
    for segment in ${segments[@]+"${segments[@]}"}; do
        read -ra toks <<<"$segment"
        strip_redirects
        [ ${#toks[@]} -gt 0 ] || continue
        [ $flat_pass -eq 1 ] || text_only "${toks[@]}" || run_flat=1
        find_commands
        git_sub_at=-1
        for ((i = 0; i < ${#toks[@]}; i++)); do
            case "${toks[$i]}" in
                git)
                    message=0
                    check_git "$i" "${toks[@]:$((i + 1))}"
                    [ $message -eq 1 ] && break # the rest of the segment is a commit message
                    ;;
                rm) [ "$i" -eq "$git_sub_at" ] || check_rm "${toks[@]:$((i + 1))}" ;;
                GIT_CONFIG*=*) config_override "${toks[$i]}" ;;
            esac
        done
        for ((k = 0; k < ${#cmds[@]}; k++)); do
            check_command "${cmds[$k]}" "${direct[$k]}"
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
stdin_pass=0
code_pass=0
run_flat=0
stdin_shell=0
interp_code=0
case "$body_free" in *"\$("* |*'`'* | *'<('* | *'>('*) run_flat=1 ;; esac
scan "$data"
if [ $run_flat -eq 1 ]; then
    flat_pass=1
    scan "$flat"
fi
# Text piped into a shell or an interpreter runs as code: scan what echo or printf would feed it.
if [ $stdin_shell -eq 1 ]; then
    flat_pass=1
    stdin_pass=1
    scan "$(sed -E 's/(^|;)[[:space:]]*(echo|printf)([[:space:]]+-[A-Za-z]+)*[[:space:]]+/\1/g' <<<"$flat")"
fi
if [ $interp_code -eq 1 ] || [ -n "$code_body" ]; then
    while IFS= read -r token; do
        [ -n "$token" ] && is_secret_env "$token" && secret_block "$token"
    done <<<"$(tr -s " \t\n(){},;\"\`+<>|&'\133\135" '\n' <<<"$flat_words $code_words")"
    flat_pass=1
    stdin_pass=0
    code_pass=1
    scan "$(tr '\133\135{},' '     ' <<<"$flat;$code_flat")"
fi

exit 0
