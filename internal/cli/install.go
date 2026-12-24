package cli

import (
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
)

type link struct{ src, dest string }

// codexInstalled is true when the command or its home folder exists (a leftover ~/.codex keeps
// its links managed; delete it to stop that).
func (a *App) codexInstalled() bool { return installed("codex") || isDir(a.CodexHome) }

// links lists every managed link. Codex links count only when Codex is installed.
func (a *App) links() []link {
	var all []link
	add := func(src, dest string) { all = append(all, link{src, dest}) }
	each := func(srcDir, suffix, destDir string) {
		for _, file := range filesWithSuffix(filepath.Join(a.Root, srcDir), suffix) {
			add(file, filepath.Join(destDir, filepath.Base(file)))
		}
	}
	for _, skill := range a.skills() {
		if isFile(filepath.Join(skill, "SKILL.md")) {
			add(skill, filepath.Join(a.ClaudeHome, "skills", filepath.Base(skill)))
			add(skill, filepath.Join(a.AgentsHome, "skills", filepath.Base(skill)))
		}
	}
	instructions := filepath.Join(a.Root, "global/AGENTS.md")
	add(instructions, filepath.Join(a.ClaudeHome, "CLAUDE.md"))
	each("global/claude/agents", ".md", filepath.Join(a.ClaudeHome, "agents"))
	each("global/claude/rules", ".md", filepath.Join(a.ClaudeHome, "rules"))
	if a.codexInstalled() {
		add(instructions, filepath.Join(a.CodexHome, "AGENTS.md"))
		each("global/codex/agents", ".toml", filepath.Join(a.CodexHome, "agents"))
		each("global/codex/rules", ".rules", filepath.Join(a.CodexHome, "rules"))
	}
	add(filepath.Join(a.Root, "bin/harness"), filepath.Join(a.Home, ".local/bin/harness"))
	if status := filepath.Join(a.Root, "global/claude/statusline.sh"); isFile(status) {
		add(status, filepath.Join(a.ClaudeHome, "statusline.sh"))
	}
	return all
}

// skills lists the skill folders of this checkout.
func (a *App) skills() []string {
	return slices.DeleteFunc(children(filepath.Join(a.Root, "skills"), func(string) bool { return true }),
		func(path string) bool { return !isDir(path) })
}

// ours is true for a link into this checkout.
func (a *App) ours(path string) bool { return strings.HasPrefix(readlink(path), a.Root+"/") }

// staleLinks lists the broken links in managed folders that point into this checkout.
func (a *App) staleLinks() []string {
	managed := map[string]bool{}
	for _, l := range a.links() {
		managed[l.dest] = true
	}
	var stale []string
	for _, dir := range []string{
		filepath.Join(a.ClaudeHome, "skills"), filepath.Join(a.ClaudeHome, "agents"),
		filepath.Join(a.ClaudeHome, "rules"), filepath.Join(a.ClaudeHome, "hooks"),
		filepath.Join(a.AgentsHome, "skills"), filepath.Join(a.CodexHome, "skills"),
		filepath.Join(a.CodexHome, "agents"), filepath.Join(a.CodexHome, "rules"), filepath.Join(a.CodexHome, "hooks"),
	} {
		entries, _ := os.ReadDir(dir)
		for _, entry := range entries {
			if path := filepath.Join(dir, entry.Name()); isLink(path) && !exists(path) && !managed[path] && a.ours(path) {
				stale = append(stale, path)
			}
		}
	}
	return stale
}

func (a *App) link(l link) error {
	// The path already resolves to the source through a linked parent folder. Replacing it would
	// delete the source.
	if !isLink(l.dest) && sameFile(l.dest, l.src) {
		return nil
	}
	if readlink(l.dest) == l.src {
		return nil
	}
	// A path conflicts when it holds something that isn't ours. A broken link holds nothing.
	if exists(l.dest) && !a.ours(l.dest) {
		replace, err := a.resolveConflict(l)
		if err != nil || !replace {
			return err
		}
		if a.dryRun {
			a.dry("would back up and replace %s", a.pretty(l.dest))
			return nil
		}
		if err := os.RemoveAll(l.dest); err != nil {
			return err
		}
	} else if a.dryRun {
		a.dry("would link %s", a.pretty(l.dest))
		return nil
	} else if isLink(l.dest) {
		if err := os.Remove(l.dest); err != nil {
			return err
		}
	}
	if err := os.MkdirAll(filepath.Dir(l.dest), 0o755); err != nil {
		return err
	}
	if err := os.Symlink(l.src, l.dest); err != nil {
		return err
	}
	a.ok("%s", a.pretty(l.dest))
	return nil
}

// resolveConflict says whether to replace a file that isn't ours, and backs it up first.
func (a *App) resolveConflict(l link) (bool, error) {
	name := a.pretty(l.dest)
	if a.force {
		if a.dryRun {
			return true, nil
		}
		return true, a.backUp(l.dest)
	}
	if !isTerminal(os.Stdin) {
		a.skip("%s exists and differs (kept; re-run with --force to replace it, with a backup)", name)
		return false, nil
	}
	if a.dryRun {
		a.dry("would ask whether to replace %s", name)
		return false, nil
	}
	a.say("")
	a.warn("%s exists and differs from the harness", name)
	for {
		choice, err := a.ask("  [r]eplace (backup kept) / [k]eep local / [d]iff / [q]uit: ")
		if err != nil {
			return false, err
		}
		switch strings.ToLower(choice) {
		case "r":
			return true, a.backUp(l.dest)
		case "k":
			a.skip("%s (kept local)", name)
			return false, nil
		case "d":
			_ = show("", "diff", "-r", l.dest, l.src) // status 1 only says that they differ
		case "q":
			return false, fmt.Errorf("aborted")
		}
	}
}

func (a *App) install() error {
	for _, home := range []string{a.ClaudeHome, a.CodexHome, a.AgentsHome} {
		if !strings.HasPrefix(home, a.Home+"/") {
			return fmt.Errorf("%s must be inside $HOME so backups can be restored", home)
		}
	}
	if a.dryRun {
		a.say("%s", a.paint(bold, "Dry run: nothing will change"))
	}
	a.say("Installing the harness from %s", a.pretty(a.Root))
	a.say("")

	for _, l := range a.links() {
		if err := a.link(l); err != nil {
			return err
		}
	}
	if err := a.mergeSettings(filepath.Join(a.Root, "global/claude/settings.json"), filepath.Join(a.ClaudeHome, "settings.json")); err != nil {
		return err
	}
	a.installSkillPacks()
	if a.codexInstalled() {
		if err := a.mergeSettings("", filepath.Join(a.CodexHome, "hooks.json")); err != nil {
			return err
		}
	} else {
		a.skip("Codex not found; its links were skipped (install Codex, then re-run)")
	}
	for _, path := range a.staleLinks() {
		if a.dryRun {
			a.dry("would remove broken link %s", a.pretty(path))
			continue
		}
		if err := os.Remove(path); err != nil {
			return err
		}
		a.ok("removed broken link %s", a.pretty(path))
	}
	a.reportHeld()

	if a.dryRun {
		a.say("")
		a.say("Run without --dry-run to apply.")
		return nil
	}
	a.reportBackup()
	a.say("")
	a.say("Done. Run 'harness doctor' to check the setup.")
	return nil
}

// ------------------------------------------------------------- skill packs

// pack is a line of a skill-packs.txt: skills from another author's repository.
type pack struct {
	stack, repo string
	skills      []string
}

// readPacks reads "[<stack>] <repo> <skill>..." lines; # starts a comment line.
func readPacks(path string, withStack bool) []pack {
	data, _ := os.ReadFile(path)
	var packs []pack
	for _, line := range lines(string(data)) {
		words := strings.Fields(line)
		if len(words) == 0 || strings.HasPrefix(words[0], "#") {
			continue
		}
		var p pack
		if withStack {
			p.stack, words = words[0], words[1:]
		}
		if len(words) > 1 {
			p.repo, p.skills = words[0], words[1:]
			packs = append(packs, p)
		}
	}
	return packs
}

// packGaps lists the global packs with only the skills that are missing for either tool.
func (a *App) packGaps() []pack {
	packs := readPacks(filepath.Join(a.Root, "global/skill-packs.txt"), false)
	for i := range packs {
		packs[i].skills = slices.DeleteFunc(packs[i].skills, func(skill string) bool {
			return isFile(filepath.Join(a.AgentsHome, "skills", skill, "SKILL.md")) &&
				isFile(filepath.Join(a.ClaudeHome, "skills", skill, "SKILL.md"))
		})
	}
	return packs
}

func (a *App) installSkillPacks() {
	for _, p := range a.packGaps() {
		names := strings.Join(p.skills, " ")
		switch {
		case len(p.skills) == 0:
		case !installed("npx"):
			a.warn("npx not found; skipped %s (%s)", p.repo, names)
		case a.dryRun:
			a.dry("would install %s: %s", p.repo, names)
		default:
			if _, err := addSkills("", p, "-g"); err != nil {
				a.warn("skills from %s failed to install (network?); re-run harness install later", p.repo)
			} else {
				a.ok("skills from %s: %s", p.repo, names)
			}
		}
	}
}

// addSkills installs a pack for both tools by reference, with the pinned skills CLI.
func addSkills(dir string, p pack, extra ...string) (string, error) {
	args := []string{"-y", skillsCLI, "add", p.repo}
	for _, skill := range p.skills {
		args = append(args, "--skill", skill)
	}
	args = append(args, extra...)
	return run(dir, "npx", append(args, "-a", "claude-code", "-a", "codex", "-y")...)
}
