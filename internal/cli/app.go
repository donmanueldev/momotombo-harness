// Package cli holds the harness commands.
package cli

import (
	"bufio"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

// skillsCLI pins the tool that installs skills from other authors.
const skillsCLI = "skills@1.8.1"

// errFailed ends a command with status 1 when it already explained why.
var errFailed = errors.New("failed")

// App is one run of the CLI: where things live, the options, and the backup in progress.
type App struct {
	Root       string // this checkout
	Home       string
	ClaudeHome string
	CodexHome  string
	AgentsHome string
	BackupDir  string // backups hold copies of private config, so they live outside the checkout
	// HeldRoot holds the repositories where the agent commits, pushes, or opens a PR only when the
	// user asks (global/AGENTS.md says so too). `harness hold` backs that with local ask rules.
	HeldRoot string

	dryRun    bool
	force     bool
	assumeYes bool
	noCodely  bool
	stacks    string
	dir       string
	hold      string
	sub       string

	stdin  *bufio.Reader
	colors bool
	backup *backup
}

func newApp() (*App, error) {
	home := os.Getenv("HOME")
	if home == "" {
		return nil, errors.New("HOME is not set")
	}
	home = filepath.Clean(home)
	exe, err := os.Executable()
	if err != nil {
		return nil, err
	}
	if exe, err = filepath.EvalSymlinks(exe); err != nil {
		return nil, err
	}
	state := envOr("XDG_STATE_HOME", filepath.Join(home, ".local/state"))
	return &App{
		Root:       filepath.Dir(filepath.Dir(exe)), // the binary is <checkout>/.build/harness
		Home:       home,
		ClaudeHome: filepath.Join(home, ".claude"),
		CodexHome:  filepath.Clean(envOr("CODEX_HOME", filepath.Join(home, ".codex"))),
		AgentsHome: filepath.Join(home, ".agents"),
		BackupDir:  envOr("HARNESS_BACKUP_DIR", filepath.Join(state, "momotombo-harness/backups")),
		HeldRoot:   filepath.Join(home, "BN"),
		hold:       "list",
		stdin:      bufio.NewReader(os.Stdin),
		colors:     isTerminal(os.Stdout),
	}, nil
}

func envOr(name, fallback string) string {
	if value := os.Getenv(name); value != "" {
		return value
	}
	return fallback
}

// isTerminal is good enough without a dependency: a character device that isn't /dev/null.
func isTerminal(f *os.File) bool {
	info, err := f.Stat()
	if err != nil || info.Mode()&os.ModeCharDevice == 0 {
		return false
	}
	null, err := os.Stat(os.DevNull)
	return err != nil || !os.SameFile(info, null)
}

// ---------------------------------------------------------------- messages

const (
	green  = "\033[0;32m"
	yellow = "\033[0;33m"
	red    = "\033[0;31m"
	blue   = "\033[0;34m"
	bold   = "\033[1m"
)

func (a *App) paint(color, text string) string {
	if !a.colors {
		return text
	}
	return color + text + "\033[0m"
}

func (a *App) say(format string, args ...any) { fmt.Printf(format+"\n", args...) }
func (a *App) mark(color, mark, format string, args []any) {
	fmt.Println(a.paint(color, mark) + " " + fmt.Sprintf(format, args...))
}
func (a *App) ok(format string, args ...any)   { a.mark(green, "✓", format, args) }
func (a *App) skip(format string, args ...any) { a.mark(yellow, "○", format, args) }
func (a *App) warn(format string, args ...any) { a.mark(yellow, "⚠", format, args) }
func (a *App) fail(format string, args ...any) { a.mark(red, "✗", format, args) }
func (a *App) dry(format string, args ...any)  { a.mark(blue, "[dry-run]", format, args) }

// pretty shortens the home folder to ~.
func (a *App) pretty(path string) string {
	if path == a.Home {
		return "~"
	}
	if rest, ok := strings.CutPrefix(path, a.Home+"/"); ok {
		return "~/" + rest
	}
	return path
}

// ask prints a prompt on stderr and reads one line. An error means that nobody can answer.
func (a *App) ask(prompt string) (string, error) {
	fmt.Fprint(os.Stderr, prompt)
	line, err := a.stdin.ReadString('\n')
	if err != nil {
		return "", errors.New("aborted")
	}
	return strings.TrimSpace(line), nil
}

// ------------------------------------------------------------------- files

// exists follows links: a broken link doesn't exist.
func exists(path string) bool { _, err := os.Stat(path); return err == nil }

func isFile(path string) bool {
	info, err := os.Stat(path)
	return err == nil && info.Mode().IsRegular()
}

func isDir(path string) bool {
	info, err := os.Stat(path)
	return err == nil && info.IsDir()
}

func isLink(path string) bool {
	info, err := os.Lstat(path)
	return err == nil && info.Mode()&os.ModeSymlink != 0
}

// present is true for anything at the path, a broken link included.
func present(path string) bool { _, err := os.Lstat(path); return err == nil }

func readlink(path string) string { target, _ := os.Readlink(path); return target }

func sameFile(a, b string) bool {
	x, errX := os.Stat(a)
	y, errY := os.Stat(b)
	return errX == nil && errY == nil && os.SameFile(x, y)
}

// physical resolves every link in a path.
func physical(path string) (string, error) {
	abs, err := filepath.Abs(path)
	if err != nil {
		return "", err
	}
	return filepath.EvalSymlinks(abs)
}

// children lists a folder's entries whose name matches, sorted, without the hidden ones.
func children(dir string, match func(name string) bool) []string {
	entries, _ := os.ReadDir(dir)
	var paths []string
	for _, entry := range entries {
		if name := entry.Name(); !strings.HasPrefix(name, ".") && match(name) {
			paths = append(paths, filepath.Join(dir, name))
		}
	}
	return paths
}

func filesWithSuffix(dir, suffix string) []string {
	var files []string
	for _, path := range children(dir, func(name string) bool { return strings.HasSuffix(name, suffix) }) {
		if isFile(path) {
			files = append(files, path)
		}
	}
	return files
}

func stem(path string) string {
	base := filepath.Base(path)
	return strings.TrimSuffix(base, filepath.Ext(base))
}

// copyPath copies a file, a link, or a folder with everything in it. Links are copied as links.
func copyPath(src, dest string) error {
	info, err := os.Lstat(src)
	if err != nil {
		return err
	}
	switch {
	case info.Mode()&os.ModeSymlink != 0:
		return os.Symlink(readlink(src), dest)
	case info.IsDir():
		if err := os.Mkdir(dest, info.Mode().Perm()|0o700); err != nil {
			return err
		}
		entries, err := os.ReadDir(src)
		if err != nil {
			return err
		}
		for _, entry := range entries {
			if err := copyPath(filepath.Join(src, entry.Name()), filepath.Join(dest, entry.Name())); err != nil {
				return err
			}
		}
		return nil
	case info.Mode().IsRegular():
		data, err := os.ReadFile(src)
		if err != nil {
			return err
		}
		return os.WriteFile(dest, data, info.Mode().Perm())
	}
	return fmt.Errorf("%s is not a file, a link, or a folder", src)
}

// writeFile creates the folders above the file. An existing file keeps its permissions.
func writeFile(path, content string) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	return os.WriteFile(path, []byte(content), 0o644)
}

// ---------------------------------------------------------------- programs

func installed(program string) bool { _, err := exec.LookPath(program); return err == nil }

// git runs a git command in dir and returns its output without the final newline.
func git(dir string, args ...string) (string, error) {
	out, err := exec.Command("git", append([]string{"-C", dir}, args...)...).Output()
	return strings.TrimRight(string(out), "\n"), err
}

func gitOK(dir string, args ...string) bool { _, err := git(dir, args...); return err == nil }

func versioned(dir, file string) bool { return gitOK(dir, "ls-files", "--error-unmatch", file) }

// run executes a program in dir with no input, and returns what it printed.
func run(dir, program string, args ...string) (string, error) {
	cmd := exec.Command(program, args...)
	cmd.Dir = dir
	out, err := cmd.CombinedOutput()
	return string(out), err
}

// show executes a program in dir that writes straight to the terminal.
func show(dir, program string, args ...string) error {
	cmd := exec.Command(program, args...)
	cmd.Dir = dir
	cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
	return cmd.Run()
}

func lines(text string) []string {
	if text == "" {
		return nil
	}
	return strings.Split(strings.TrimSuffix(text, "\n"), "\n")
}
