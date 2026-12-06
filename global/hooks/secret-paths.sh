#!/bin/bash
# Sourced by guard-bash.sh and read-guard.sh.
# A dotenv file holding real secrets: .env or .env.<anything>, except committed templates. Sees through
# backslashes, case (macOS filesystems are case-insensitive), opt=value forms (dd if=.env, --file=.env),
# {a,b} braces, and globs that could expand to one (.env*, .e?v, .[e]nv, .*).
is_secret_env() {
    local t=${1//\\/} base prefix pre rest alt c i=0 depth=0 candidate found=1
    local alts=()
    case "$t" in *.*) ;; *) return 1 ;; esac
    t=${t##*=}
    t=${t##*:}
    t=${t#@}
    if [[ "$t" == *\{*,*\}* ]]; then
        pre=${t%%\{*}
        rest=${t#*\{}
        alt=""
        while [ $i -lt ${#rest} ]; do
            c=${rest:$i:1}
            case "$c" in
                \{) depth=$((depth + 1)) ;;
                \}) [ $depth -eq 0 ] && break
                    depth=$((depth - 1)) ;;
                ,) [ $depth -eq 0 ] && { alts+=("$alt"); alt=""; i=$((i + 1)); continue; } ;;
            esac
            alt+=$c
            i=$((i + 1))
        done
        alts+=("$alt")
        rest=${rest:$((i + 1))}
        for alt in "${alts[@]}"; do
            is_secret_env "$pre$alt$rest" && return 0
        done
        return 1
    fi
    base=${t##*/}
    shopt -s nocasematch
    case "$base" in
        .env*.example | .env*.sample | .env*.template | .env*.dist) ;;
        .env | .env.*) found=0 ;;
        [.\[]*[\*\?\[]* | \[*)
            prefix=${base%%[\*\?\[]*}
            if [ ${#prefix} -ge 2 ] && [[ ".env" == "$prefix"* || "$prefix" == .env* ]]; then
                found=0
            else
                for candidate in .env .env.local .env.production .env.prod .env.staging .env.development .env.dev .env.testing .env.test .env.keys .env.vault .env.backup; do
                    # shellcheck disable=SC2053 # the right side is a glob pattern on purpose
                    if [[ $candidate == $base ]]; then found=0; break; fi
                done
            fi
            ;;
    esac
    shopt -u nocasematch
    return $found
}
