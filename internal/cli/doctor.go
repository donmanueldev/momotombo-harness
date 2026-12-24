package cli

import (
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
)

func (a *App) status() error {
	linked, problems := 0, 0
	for _, l := range a.links() {
		if readlink(l.dest) == l.src {
			linked++
			continue
		}
		state := "not installed"
		if isLink(l.dest) && !exists(l.dest) {
			state = "broken link"
		} else if present(l.dest) {
			state = "local copy differs (harness install --force replaces it)"
		}
		a.fail("%s: %s", a.pretty(l.dest), state)
		problems++
	}
	for _, path := range a.staleLinks() {
		a.fail("%s: broken link to a file this checkout no longer has", a.pretty(path))
		problems++
	}
	if problems > 0 {
		a.say("%d links installed, %d need attention (run: harness install)", linked, problems)
		return errFailed
	}
	a.ok("%d links installed", linked)
	return nil
}

var versionNumber = regexp.MustCompile(`[0-9]+(\.[0-9]+)+`)

func versionOf(program string, args ...string) string {
	out, _ := exec.Command(program, args...).Output()
	first, _, _ := strings.Cut(string(out), "\n")
	return versionNumber.FindString(first)
}

func (a *App) doctor() error {
	var result error
	a.say("%s", a.paint(bold, "Tools"))
	for _, tool := range []string{"git", "jq"} { // jq: the status line reads its input with it
		if installed(tool) {
			a.ok("%s %s", tool, versionOf(tool, "--version"))
		} else {
			a.fail("%s missing (required)", tool)
			result = errFailed
		}
	}
	if installed("go") {
		a.ok("go %s", versionOf("go", "version"))
	} else {
		a.warn("go missing (needed to build harness again after an update: brew install go)")
	}
	for _, tool := range []string{"claude", "codex", "gh", "node"} {
		if installed(tool) {
			a.ok("%s %s", tool, versionOf(tool, "--version"))
		} else {
			a.warn("%s missing (optional)", tool)
		}
	}
	// In a cloud session this means the environment lacks the GIT_AUTHOR_* and GIT_COMMITTER_* variables.
	if author, _ := git(".", "var", "GIT_AUTHOR_IDENT"); strings.HasPrefix(author, "Claude ") {
		a.warn("commits here are authored by Claude; set the four GIT_* variables (README, Work in the cloud)")
	}
	local := filepath.Join(a.Home, ".local/bin")
	if slices.Contains(filepath.SplitList(os.Getenv("PATH")), local) {
		a.ok("%s is on PATH (harness command)", a.pretty(local))
	} else {
		a.warn("%s is not on PATH, so the 'harness' command isn't found; add it to your shell profile", a.pretty(local))
	}

	a.say("")
	a.say("%s", a.paint(bold, "Links"))
	if a.status() != nil {
		result = errFailed
	}

	a.say("")
	a.say("%s", a.paint(bold, "Settings"))
	left := false
	for _, file := range []string{filepath.Join(a.ClaudeHome, "settings.json"), filepath.Join(a.CodexHome, "hooks.json")} {
		for _, script := range retiredIn(file) {
			a.fail("%s still runs %s, which no longer exists (run: harness install)", a.pretty(file), script)
			result, left = errFailed, true
		}
	}
	if !left {
		a.ok("no retired harness hooks")
	}
	for _, p := range a.packGaps() {
		if len(p.skills) > 0 {
			a.warn("skills from %s missing: %s (run: harness install)", p.repo, strings.Join(p.skills, " "))
		} else {
			a.ok("skills from %s", p.repo)
		}
	}
	if a.reportHeld() != nil {
		result = errFailed
	}
	if !a.codexInstalled() {
		a.skip("Codex not installed; its links are skipped")
	}
	return result
}
