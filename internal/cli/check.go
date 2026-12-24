package cli

import (
	"errors"
	"fmt"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
)

// suitesFor returns the bats suites that cover each changed path, for `harness check --fast`.
// Docs-only changes need none: validate already checks the skill and agent files.
func suitesFor(path string) []string {
	const cloud, codex, evals, harness, project = "tests/cloud.bats", "tests/codex.bats", "tests/evals.bats", "tests/harness.bats", "tests/init.bats"
	in := func(folders ...string) bool {
		return slices.ContainsFunc(folders, func(folder string) bool { return strings.HasPrefix(path, folder) })
	}
	switch {
	case in("tests/evals/"):
		return []string{evals}
	case in("tests/") && strings.HasSuffix(path, ".bats"):
		return []string{path}
	case strings.HasSuffix(path, "_test.go"):
		return nil // go test runs them
	case path == "bin/harness", path == "go.mod", in("cmd/", "internal/"):
		return []string{cloud, harness, project}
	case path == "skills/momotombo-mode/playbooks/heavy-work.md":
		return []string{cloud, harness}
	case path == "global/AGENTS.md", path == "global/skill-packs.txt", in("global/claude/", "skills/"):
		return []string{harness}
	case in("global/codex/"):
		return []string{codex}
	case in("project/claude/", ".claude/"):
		return []string{cloud}
	case path == "project/held-settings.json":
		return []string{harness}
	case in("project/"):
		return []string{project}
	}
	return nil
}

func (a *App) changedFiles() []string {
	changed, _ := git(a.Root, "diff", "--name-only", "HEAD")
	added, _ := git(a.Root, "ls-files", "--others", "--exclude-standard")
	return append(lines(changed), lines(added)...)
}

func (a *App) check(args []string) error {
	fast, list := false, false
	for _, arg := range args {
		switch arg {
		case "--fast":
			fast = true
		case "--list":
			list = true
		case "-h", "--help":
			a.help()
			return nil
		default:
			return fmt.Errorf("unexpected argument: %s (usage: harness check [--fast] [--list])", arg)
		}
	}
	var suites []string
	if fast {
		for _, path := range a.changedFiles() {
			suites = append(suites, suitesFor(path)...)
		}
		slices.Sort(suites)
		suites = slices.DeleteFunc(slices.Compact(suites), func(suite string) bool { return !isFile(filepath.Join(a.Root, suite)) })
	} else {
		for _, suite := range filesWithSuffix(filepath.Join(a.Root, "tests"), ".bats") {
			suites = append(suites, "tests/"+filepath.Base(suite))
		}
	}
	if list {
		for _, suite := range suites {
			a.say("%s", suite)
		}
		return nil
	}

	var result error
	if installed("shellcheck") {
		scripts := []string{"bin/harness", "global/claude/statusline.sh"}
		for _, script := range filesWithSuffix(filepath.Join(a.Root, "tests/evals"), ".sh") {
			scripts = append(scripts, "tests/evals/"+filepath.Base(script))
		}
		if show(a.Root, "shellcheck", scripts...) != nil {
			result = errFailed
		}
	} else {
		a.warn("shellcheck not found; skipped (brew install shellcheck)")
	}
	if a.validate() != nil {
		result = errFailed
	}
	if err := a.checkGo(); err != nil {
		if !errors.Is(err, errFailed) {
			a.fail("%s", err)
		}
		result = errFailed
	}
	if len(suites) > 0 {
		if !installed("bats") {
			return errors.New("bats is required (brew install bats-core)")
		}
		if show(a.Root, "bats", suites...) != nil {
			result = errFailed
		}
	}
	return result
}

// checkGo runs gofmt, go vet, and go test on the CLI's own source.
func (a *App) checkGo() error {
	if !isFile(filepath.Join(a.Root, "go.mod")) {
		return nil
	}
	if !installed("go") {
		return errors.New("go is required (brew install go)")
	}
	var result error
	cmd := exec.Command("gofmt", "-l", "cmd", "internal")
	cmd.Dir = a.Root
	if out, err := cmd.CombinedOutput(); err != nil {
		a.fail("gofmt: %s\n%s", err, strings.TrimSpace(string(out)))
		result = errFailed
	} else if len(out) > 0 {
		a.fail("gofmt: these files need formatting (run: gofmt -w cmd internal)\n%s", strings.TrimSpace(string(out)))
		result = errFailed
	}
	for _, args := range [][]string{{"vet", "./..."}, {"test", "./..."}} {
		if show(a.Root, "go", args...) != nil {
			result = errFailed
		}
	}
	return result
}
