package cli

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"github.com/donmanueldev/momotombo-harness/internal/jsonx"
)

type backup struct {
	path  string
	items []any
}

// backUp copies a path under $HOME (or records the target of a link) into this run's backup.
func (a *App) backUp(src string) error {
	stopped := func(err error) error {
		return fmt.Errorf("could not back up %s; it was left in place and the install stopped (%w)", a.pretty(src), err)
	}
	if a.backup == nil {
		path := filepath.Join(a.BackupDir, time.Now().Format("20060102_150405"))
		for present(path) {
			path += "-1"
		}
		if err := os.MkdirAll(path, 0o700); err != nil {
			return stopped(err)
		}
		if err := os.Chmod(a.BackupDir, 0o700); err != nil {
			return stopped(err)
		}
		a.backup = &backup{path: path}
	}
	rel, err := filepath.Rel(a.Home, src)
	if err != nil {
		return stopped(err)
	}
	dest := filepath.Join(a.backup.path, rel)
	if err := os.MkdirAll(filepath.Dir(dest), 0o755); err != nil {
		return stopped(err)
	}
	if isLink(src) {
		err = os.WriteFile(dest+".symlink", []byte(readlink(src)+"\n"), 0o644)
	} else {
		err = copyPath(src, dest)
	}
	if err != nil {
		return stopped(err)
	}
	a.backup.items = append(a.backup.items, rel)
	// Rewritten after every item, so an aborted install still leaves a restorable backup.
	host, _ := os.Hostname()
	manifest := jsonx.NewObject()
	manifest.Set("timestamp", time.Now().UTC().Format("2006-01-02T15:04:05Z"))
	manifest.Set("operation", "install")
	manifest.Set("items", a.backup.items)
	manifest.Set("hostname", host)
	if err := writeFile(filepath.Join(a.backup.path, "manifest.json"), jsonx.Format(manifest, "  ")+"\n"); err != nil {
		return fmt.Errorf("could not write the backup manifest in %s; the install stopped", a.pretty(a.backup.path))
	}
	return nil
}

func (a *App) reportBackup() {
	if a.backup == nil || len(a.backup.items) == 0 {
		return
	}
	a.say("")
	a.say("%s %s  (restore with: harness undo)", a.paint(blue, "Backup saved:"), a.pretty(a.backup.path))
}

// latestBackup returns the newest backup that wasn't restored yet, or "".
func (a *App) latestBackup() string {
	dirs := children(a.BackupDir, func(name string) bool { return !strings.HasSuffix(name, ".restored") })
	for _, dir := range slices.Backward(dirs) {
		if isFile(filepath.Join(dir, "manifest.json")) {
			return dir
		}
	}
	return ""
}

func (a *App) undo() error {
	latest := a.latestBackup()
	if latest == "" {
		return fmt.Errorf("no backup to restore in %s", a.pretty(a.BackupDir))
	}
	manifest, err := jsonx.ReadObject(filepath.Join(latest, "manifest.json"))
	if err != nil {
		return fmt.Errorf("the manifest in %s can't be read: %w", a.pretty(latest), err)
	}
	a.say("%s (%s, %s)", a.paint(bold, "Restore "+filepath.Base(latest)), manifest.String("operation"), manifest.String("timestamp"))
	var items []string
	for _, value := range manifest.Array("items") {
		item, _ := value.(string)
		if item == "" || strings.HasPrefix(item, "/") || slices.Contains(strings.Split(item, "/"), "..") {
			return fmt.Errorf("unsafe path in manifest: %v", value)
		}
		saved := filepath.Join(latest, item)
		if !exists(saved) && !isFile(saved+".symlink") {
			return fmt.Errorf("backup is missing %s; nothing was restored", item)
		}
		a.say("  ~/%s", item)
		items = append(items, item)
	}
	if a.dryRun {
		a.dry("would restore %d item(s)", len(items))
		return nil
	}
	if !a.assumeYes {
		if !isTerminal(os.Stdin) {
			return errors.New("refusing to restore without confirmation (pass --yes)")
		}
		answer, err := a.ask("Restore these items? [y/N] ")
		if err != nil || !strings.EqualFold(answer, "y") {
			return errors.New("aborted")
		}
	}
	for _, item := range items {
		if err := a.restore(filepath.Join(latest, item), filepath.Join(a.Home, item), item); err != nil {
			return err
		}
	}
	return os.Rename(latest, latest+".restored")
}

func (a *App) restore(saved, dest, item string) error {
	if isLink(dest) || isFile(dest) {
		if err := os.Remove(dest); err != nil {
			return err
		}
	} else if present(dest) {
		a.warn("%s is a directory that the harness didn't create; skipped", dest)
		return nil
	}
	if err := os.MkdirAll(filepath.Dir(dest), 0o755); err != nil {
		return err
	}
	var err error
	if target, readErr := os.ReadFile(saved + ".symlink"); readErr == nil {
		err = os.Symlink(strings.TrimSuffix(string(target), "\n"), dest)
	} else {
		err = copyPath(saved, dest)
	}
	if err == nil {
		a.ok("restored ~/%s", item)
	}
	return err
}
