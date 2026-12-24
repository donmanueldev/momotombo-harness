package cli

import (
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"github.com/donmanueldev/momotombo-harness/internal/jsonx"
)

const localSettings = ".claude/settings.local.json"

// dependencyDirs are never searched for repositories.
var dependencyDirs = []string{"node_modules", "Pods", "vendor"}

// gitFolders returns every folder under root that holds a .git (a folder in a clone, a file in a
// worktree or a submodule), down to depth levels below root. It follows root, no other link.
func gitFolders(root string, depth int) []string {
	entries, _ := os.ReadDir(root)
	var found []string
	for _, entry := range entries {
		switch {
		case entry.Name() == ".git":
			found = append(found, root)
		case entry.IsDir() && depth > 0 && !slices.Contains(dependencyDirs, entry.Name()):
			found = append(found, gitFolders(filepath.Join(root, entry.Name()), depth-1)...)
		}
	}
	return found
}

// heldDirs lists where a session can start under HeldRoot: the folder itself, every repository or
// worktree in it (also behind a linked subfolder), and the plain folders that lead to one.
func (a *App) heldDirs() []string {
	if !isDir(a.HeldRoot) {
		return nil
	}
	roots := []string{a.HeldRoot}
	for _, path := range children(a.HeldRoot, func(string) bool { return true }) {
		if isLink(path) && isDir(path) {
			roots = append(roots, path)
		}
	}
	dirs := []string{a.HeldRoot}
	const anyDepth = 1 << 10
	for _, root := range roots {
		for _, dir := range gitFolders(root, anyDepth) {
			dirs = append(dirs, dir)
			// Inside another repository (a submodule), the folders above belong to that repository.
			for dir = filepath.Dir(dir); len(dir) > len(a.HeldRoot) && !exists(filepath.Join(dir, ".git")); dir = filepath.Dir(dir) {
				dirs = append(dirs, dir)
			}
		}
	}
	slices.Sort(dirs)
	return slices.Compact(dirs)
}

// heldRules are the ask rules of project/held-settings.json.
func (a *App) heldRules() ([]any, error) {
	file := filepath.Join(a.Root, "project/held-settings.json")
	settings, err := jsonx.ReadObject(file)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", a.pretty(file), err)
	}
	if permissions := settings.Object("permissions"); permissions != nil && len(permissions.Array("ask")) > 0 {
		return permissions.Array("ask"), nil
	}
	return nil, fmt.Errorf("%s has no ask rules", a.pretty(file))
}

func askRules(settings *jsonx.Object) []any {
	if permissions := settings.Object("permissions"); permissions != nil {
		return permissions.Array("ask")
	}
	return nil
}

// without returns list minus the given rules.
func without(list, rules []any) []any {
	return slices.DeleteFunc(slices.Clone(list), func(rule any) bool {
		return slices.ContainsFunc(rules, func(other any) bool { return jsonx.Equal(rule, other) })
	})
}

func heldReady(dir string, rules []any) bool {
	settings, err := jsonx.ReadObject(filepath.Join(dir, localSettings))
	return err == nil && len(without(rules, askRules(settings))) == 0
}

// writeHeld adds or removes exactly the given rules; the rest of the file stays. It is no backup
// for undo, which restores the last install: `hold --remove` is the way back.
func (a *App) writeHeld(file string, rules []any, add bool) (bool, error) {
	if isLink(file) {
		a.warn("%s is a symlink; left unchanged", a.pretty(file))
		return false, nil
	}
	settings := jsonx.NewObject()
	if info, err := os.Stat(file); err == nil && info.Size() > 0 {
		settings, err = jsonx.ReadObject(file)
		if err != nil || !mergeable(settings) {
			a.warn("%s is not a valid JSON object; left unchanged", a.pretty(file))
			return false, nil
		}
	}
	permissions := settings.Object("permissions")
	if permissions == nil {
		permissions = jsonx.NewObject()
	}
	ask := without(permissions.Array("ask"), rules)
	if add {
		ask = append(ask, rules...)
	}
	if len(ask) > 0 {
		permissions.Set("ask", ask)
	} else {
		permissions.Delete("ask")
	}
	if permissions.Len() > 0 {
		settings.Set("permissions", permissions)
	} else {
		settings.Delete("permissions")
	}
	if settings.Len() == 0 {
		return true, os.Remove(file)
	}
	return true, writeFile(file, jsonx.Format(settings, "  ")+"\n")
}

func (a *App) runHold() error {
	if !isDir(a.HeldRoot) {
		a.skip("no %s on this machine", a.pretty(a.HeldRoot))
		return nil
	}
	rules, err := a.heldRules()
	if err != nil {
		return err
	}
	if a.hold == "remove" {
		return a.removeHeld(rules)
	}
	apply := a.hold == "apply" && !a.dryRun
	total, gaps := 0, 0
	a.say("Where the agent must ask before a commit, a push, or a PR:")
	for _, dir := range a.heldDirs() {
		total++
		name := a.pretty(dir)
		if heldReady(dir, rules) {
			a.ok("%s", name)
			continue
		}
		if !apply {
			gaps++
			a.skip("%s: no ask rules yet", name)
			continue
		}
		if versioned(dir, localSettings) {
			gaps++
			a.warn("%s: %s is versioned there; left unchanged. Until that repository stops versioning it, only the instructions hold commits back", name, localSettings)
			continue
		}
		// A repository that can't be written must not leave the next ones without rules.
		written, err := false, excludeLocalSettings(dir)
		if err == nil {
			written, err = a.writeHeld(filepath.Join(dir, localSettings), rules, true)
		}
		if err != nil {
			a.warn("%s: %s", name, err)
		}
		if !written || err != nil {
			gaps++
			continue
		}
		a.ok("%s (ask rules added)", name)
	}
	a.say("")
	switch {
	case gaps == 0:
		a.say("%d of %d ask first.", total, total)
	case apply:
		a.say("%d of %d still have no ask rules.", gaps, total)
		return errFailed
	default:
		a.say("%d of %d have no ask rules. Check the list, then run: harness hold --apply", gaps, total)
	}
	return nil
}

func (a *App) removeHeld(rules []any) error {
	var result error
	for _, dir := range a.heldDirs() {
		file := filepath.Join(dir, localSettings)
		if !isFile(file) {
			continue
		}
		if a.dryRun {
			a.dry("would remove the ask rules from %s", a.pretty(dir))
			continue
		}
		written, err := a.writeHeld(file, rules, false)
		if err != nil {
			a.warn("%s: %s", a.pretty(dir), err)
		}
		if written && err == nil {
			a.ok("%s: ask rules removed", a.pretty(dir))
		} else {
			result = errFailed
		}
	}
	return result
}

// excludeLocalSettings keeps the rules on this machine: it excludes the file in the clone, never in
// the project's .gitignore.
func excludeLocalSettings(dir string) error {
	if !gitOK(dir, "rev-parse", "--git-dir") || gitOK(dir, "check-ignore", "-q", localSettings) {
		return nil
	}
	exclude, err := git(dir, "rev-parse", "--git-path", "info/exclude")
	if err != nil {
		return err
	}
	if !filepath.IsAbs(exclude) {
		exclude = filepath.Join(dir, exclude)
	}
	current, _ := os.ReadFile(exclude)
	return writeFile(exclude, string(current)+"\n"+localSettings+"\n")
}

// reportHeld says how many held folders lack the rules, and returns errFailed when any does.
func (a *App) reportHeld() error {
	dirs := a.heldDirs()
	if len(dirs) == 0 {
		return nil
	}
	rules, err := a.heldRules()
	if err != nil {
		a.fail("%s", err)
		return errFailed
	}
	dirs = slices.DeleteFunc(dirs, func(dir string) bool { return heldReady(dir, rules) })
	if len(dirs) == 0 {
		return nil
	}
	a.fail("%d folder(s) in %s have no ask rules, so only the instructions hold commits back (see: harness hold)", len(dirs), a.pretty(a.HeldRoot))
	return errFailed
}

// held is true when a folder, or the repository a worktree belongs to, lives under HeldRoot. It
// compares files, not names, so a link or another letter case doesn't hide it.
func (a *App) held(dir string) bool {
	if !isDir(a.HeldRoot) {
		return false
	}
	paths := []string{dir}
	if common, err := git(dir, "rev-parse", "--git-common-dir"); err == nil {
		if !filepath.IsAbs(common) {
			common = filepath.Join(dir, common)
		}
		paths = append(paths, common)
	}
	for _, path := range paths {
		path, err := physical(path)
		for ; err == nil && path != "/"; path = filepath.Dir(path) {
			if sameFile(path, a.HeldRoot) {
				return true
			}
		}
	}
	return false
}

func joined(words []string) string { return strings.Join(words, ", ") }
