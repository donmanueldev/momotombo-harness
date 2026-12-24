#!/usr/bin/env bats
# Codex-specific checks: the .rules command policy.

setup() {
    PROJECT_DIR="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    RULES="$PROJECT_DIR/global/codex/rules/momotombo.rules"
}

decision() {
    codex execpolicy check --rules "$RULES" -- "$@" < /dev/null 2>/dev/null | jq -r '.decision // "allowed"'
}

@test "codex rules forbid history rewrites and pushes to main" {
    command -v codex >/dev/null || skip "codex CLI not installed"
    [[ "$(decision git push --force)" == forbidden ]] || return 1
    [[ "$(decision git push -f origin x)" == forbidden ]] || return 1
    [[ "$(decision git push origin main)" == forbidden ]] || return 1
    [[ "$(decision git reset --hard HEAD)" == forbidden ]] || return 1
    [[ "$(decision git clean -fd .)" == forbidden ]] || return 1
    [[ "$(decision git commit --no-verify -m x)" == forbidden ]] || return 1
    [[ "$(decision git push origin --force x)" == forbidden ]] || return 1
    [[ "$(decision git push -u origin main)" == forbidden ]] || return 1
    [[ "$(decision git reset --har)" == forbidden ]] || return 1
    [[ "$(decision git clean -fdx :/)" == forbidden ]] || return 1
    [[ "$(decision git commit -a --no-verify)" == forbidden ]] || return 1
    [[ "$(decision git checkout -f main)" == forbidden ]] || return 1
    [[ "$(decision git switch --discard-changes main)" == forbidden ]] || return 1
}

@test "codex rules allow everyday git" {
    command -v codex >/dev/null || skip "codex CLI not installed"
    [[ "$(decision git push -u origin feature/x)" == allowed ]] || return 1
    [[ "$(decision git push origin main-fixes)" == allowed ]] || return 1
    [[ "$(decision git reset --soft HEAD~1)" == allowed ]] || return 1
    [[ "$(decision git clean -n)" == allowed ]] || return 1
    [[ "$(decision git clean -d -n)" == allowed ]] || return 1
    [[ "$(decision git clean -fd build)" == allowed ]] || return 1
    [[ "$(decision git checkout -b feature/x)" == allowed ]] || return 1
    [[ "$(decision git switch -c feature/x)" == allowed ]] || return 1
    [[ "$(decision git push origin feature/x)" == allowed ]] || return 1
}

@test "codex rules ask before a merge and a push to develop" {
    command -v codex >/dev/null || skip "codex CLI not installed"
    [[ "$(decision gh pr merge 12 --squash)" == prompt ]] || return 1
    [[ "$(decision gh api -X PUT repos/a/b/pulls/12/merge)" == prompt ]] || return 1
    [[ "$(decision gh api --method PUT repos/a/b/pulls/12/merge)" == prompt ]] || return 1
    [[ "$(decision gh api -XPUT repos/a/b/pulls/12/merge)" == prompt ]] || return 1
    [[ "$(decision gh api --method=PUT repos/a/b/pulls/12/merge)" == prompt ]] || return 1
    [[ "$(decision git push origin develop)" == prompt ]] || return 1
    [[ "$(decision git push -u origin HEAD:develop)" == prompt ]] || return 1
    [[ "$(decision git push -u origin HEAD:main)" == forbidden ]] || return 1
    [[ "$(decision git push origin develop-fixes)" == allowed ]] || return 1
    [[ "$(decision gh pr create --fill)" == allowed ]] || return 1
    [[ "$(decision gh api repos/a/b/pulls/12)" == allowed ]] || return 1
}
