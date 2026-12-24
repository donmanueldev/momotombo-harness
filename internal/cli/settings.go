package cli

import (
	"errors"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"

	"github.com/donmanueldev/momotombo-harness/internal/jsonx"
)

// retiredHooks are the scripts that older versions wired into settings.json and hooks.json. The
// harness ships none now: install only removes these entries, and doctor flags any that is left.
var retiredHooks = []string{
	"guard-bash.sh", "read-guard.sh", "format-on-edit.sh", "comment-guard.sh",
	"stall-watch.sh", "loop-stop.sh", "quality-gate.sh",
}

// retiredHook matches a command that runs one of them from ~/.claude/hooks or ~/.codex/hooks.
// Another tool's hook with the same file name lives elsewhere and doesn't match.
var retiredHook = regexp.MustCompile(`\.(?:claude|codex)/hooks/(` +
	strings.ReplaceAll(strings.Join(retiredHooks, "|"), ".", `\.`) + `)(?:[^A-Za-z0-9_.-]|$)`)

// mergeSettings merges the versioned settings (repoFile, "" for none) into a live JSON file. Repo
// keys win, permission lists are joined, and hooks stay, except the harness's own retired ones.
func (a *App) mergeSettings(repoFile, dest string) error {
	repo := jsonx.NewObject()
	if repoFile != "" && isFile(repoFile) {
		var err error
		if repo, err = jsonx.ReadObject(repoFile); err != nil {
			return err
		}
	}
	name := a.pretty(dest)
	if isLink(dest) && !exists(dest) {
		a.warn("%s is a broken symlink; left unchanged (point it at a real file, then re-run)", name)
		return nil
	}
	current := jsonx.NewObject()
	if isFile(dest) {
		data, err := os.ReadFile(dest)
		if err != nil {
			return err
		}
		read, err := jsonx.ParseObject(data)
		switch {
		case err == nil:
			current = read
		case errors.Is(err, jsonx.ErrEmpty):
		case errors.Is(err, jsonx.ErrNotObject):
			a.warn("%s is not a JSON object; left unchanged", name)
			return nil
		default:
			a.warn("%s is not valid JSON; left unchanged", name)
			return nil
		}
	} else if repoFile == "" {
		return nil
	}
	if !mergeable(current) {
		a.warn("%s has permissions with an unexpected shape; left unchanged", name)
		return nil
	}

	merged := combine(current, repo)
	if !isLink(dest) && isFile(dest) && jsonx.Equal(merged, current) {
		return nil
	}
	if a.dryRun {
		if repoFile != "" {
			a.dry("would merge %s into %s", filepath.Base(repoFile), name)
		} else {
			a.dry("would remove the retired harness hooks from %s", name)
		}
		return nil
	}
	// Never write through a link (e.g. into a dotfiles repo): back it up, then replace it with a
	// regular file, so undo brings back the link and its untouched target.
	if exists(dest) {
		if err := a.backUp(dest); err != nil {
			return err
		}
	}
	if isLink(dest) {
		if err := os.Remove(dest); err != nil {
			return err
		}
	}
	if err := writeFile(dest, jsonx.Format(merged, "  ")+"\n"); err != nil {
		return err
	}
	a.ok("%s (merged)", name)
	return nil
}

// mergeable is false when permissions isn't an object of rule lists, so nothing in it gets lost.
func mergeable(settings *jsonx.Object) bool {
	value, _ := settings.Get("permissions")
	permissions := settings.Object("permissions")
	if permissions == nil {
		return value == nil
	}
	for _, kind := range []string{"allow", "ask", "deny"} {
		if value, _ := permissions.Get(kind); value != nil && permissions.Array(kind) == nil {
			return false
		}
	}
	return true
}

func combine(current, repo *jsonx.Object) *jsonx.Object {
	merged := jsonx.Merge(current, repo)
	if hooks := merged.Object("hooks"); hooks != nil {
		merged.Set("hooks", withoutRetiredHooks(hooks))
	}
	for _, kind := range []string{"allow", "ask", "deny"} {
		var rules []any
		for _, source := range []*jsonx.Object{current, repo} {
			if permissions := source.Object("permissions"); permissions != nil {
				rules = append(rules, permissions.Array(kind)...)
			}
		}
		if len(rules) > 0 {
			merged.Object("permissions").Set(kind, sortedUnique(rules))
		}
	}
	return merged
}

func sortedUnique(list []any) []any {
	text := func(v any) string { return jsonx.Format(v, "") }
	list = slices.Clone(list)
	slices.SortFunc(list, func(x, y any) int { return strings.Compare(text(x), text(y)) })
	return slices.CompactFunc(list, func(x, y any) bool { return text(x) == text(y) })
}

// withoutRetiredHooks drops the retired commands, the groups they leave empty, and events with no
// group. Anything with an unexpected shape stays as it is.
func withoutRetiredHooks(hooks *jsonx.Object) *jsonx.Object {
	kept := jsonx.NewObject()
	for _, event := range hooks.Keys() {
		value, _ := hooks.Get(event)
		groups, ok := value.([]any)
		if !ok {
			kept.Set(event, value)
			continue
		}
		var left []any
		for _, item := range groups {
			group, _ := item.(*jsonx.Object)
			if group == nil || len(group.Array("hooks")) == 0 {
				left = append(left, item)
				continue
			}
			commands := slices.DeleteFunc(slices.Clone(group.Array("hooks")), func(entry any) bool {
				hook, _ := entry.(*jsonx.Object)
				return hook != nil && retiredHook.MatchString(hook.String("command"))
			})
			if len(commands) > 0 {
				only := jsonx.NewObject()
				only.Set("hooks", commands)
				left = append(left, jsonx.Merge(group, only))
			}
		}
		if len(left) > 0 {
			kept.Set(event, left)
		}
	}
	return kept
}

// retiredIn lists the retired hooks that a file still runs.
func retiredIn(path string) []string {
	data, _ := os.ReadFile(path)
	var found []string
	for _, match := range retiredHook.FindAllStringSubmatch(string(data), -1) {
		if !slices.Contains(found, match[1]) {
			found = append(found, match[1])
		}
	}
	return found
}
