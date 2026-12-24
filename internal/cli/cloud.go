package cli

import (
	"errors"
	"fmt"
	"io/fs"
	"path/filepath"
	"regexp"
	"slices"
	"strings"

	"github.com/donmanueldev/momotombo-harness/internal/jsonx"
)

// The answers of `harness cloud check`, in the user's language.
const (
	inCloud = "Nube"
	mixed   = "Mixto"
	macOnly = "Solo Mac"
)

type verdict struct{ result, reason string }

var skippedFolders = append([]string{".git", "build", "DerivedData"}, dependencyDirs...)

// walkFiles lists the files under dir, relative to it, at most depth folders deep, without the
// folders that hold dependencies or build output.
func walkFiles(dir string, depth int) []string {
	var files []string
	_ = filepath.WalkDir(dir, func(path string, entry fs.DirEntry, err error) error {
		if err != nil || path == dir {
			return nil
		}
		rel, _ := filepath.Rel(dir, path)
		skip := slices.Contains(skippedFolders, entry.Name()) || strings.Count(rel, "/") >= depth
		switch {
		case skip && entry.IsDir():
			return fs.SkipDir
		case !skip && entry.Type().IsRegular():
			files = append(files, rel)
		}
		return nil
	})
	return files
}

// projectFiles lists what the cloud would clone, plus new files; outside git, the files on disk.
func projectFiles(dir string) []string {
	files := walkFiles
	if out, err := git(dir, "ls-files", "-coz", "--exclude-standard"); err == nil {
		files = func(string, int) []string { return strings.Split(out, "\x00") }
	}
	return slices.DeleteFunc(files(dir, 6), func(file string) bool {
		return slices.ContainsFunc(strings.Split(filepath.Dir(file), "/"), func(folder string) bool {
			return slices.Contains(dependencyDirs, folder)
		})
	})
}

var signingKey = regexp.MustCompile(`\.(p12|p8|mobileprovision|cer|jks|keystore)$`)

// localKeys lists the signing keys that exist only on this machine: names, never contents.
func localKeys(dir string) []string {
	var keys []string
	for _, file := range walkFiles(dir, 5) {
		if signingKey.MatchString(file) && filepath.Base(file) != "debug.keystore" && !versioned(dir, file) {
			keys = append(keys, file)
		}
	}
	slices.Sort(keys)
	return keys
}

var (
	composerFile = regexp.MustCompile(`(^|/)composer\.json$`)
	packageFile  = regexp.MustCompile(`(^|/)package\.json$`)
	tsconfigFile = regexp.MustCompile(`(^|/)tsconfig[^/]*\.json$`)
	goFile       = regexp.MustCompile(`(^|/)go\.mod$`)
	rustFile     = regexp.MustCompile(`(^|/)Cargo\.toml$`)
	pythonFile   = regexp.MustCompile(`(^|/)(pyproject\.toml|requirements\.txt)$`)
	flutterFile  = regexp.MustCompile(`(^|/)pubspec\.yaml$`)
	xcodeFile    = regexp.MustCompile(`\.(xcodeproj|xcworkspace)/|\.swift$`)
	gradleFile   = regexp.MustCompile(`(^|/)(build\.gradle(\.kts)?|libs\.versions\.toml)$`)
	deviceFile   = regexp.MustCompile(`(^|/)(platformio\.ini|sdkconfig(\.defaults)?)$|\.ino$`)
)

func (a *App) judge(dir string) verdict {
	if a.held(dir) {
		return verdict{macOnly, "a " + a.pretty(a.HeldRoot) + " repository never goes to the cloud"}
	}
	files := projectFiles(dir)
	matching := func(pattern *regexp.Regexp) []string {
		var found []string
		for _, file := range files {
			if pattern.MatchString(file) {
				found = append(found, filepath.Join(dir, file))
			}
		}
		return found
	}
	has := func(pattern *regexp.Regexp) bool { return slices.ContainsFunc(files, pattern.MatchString) }
	manifests := matching(packageFile)
	npm := npmDependencies(manifests)
	swift := has(xcodeFile)

	// What runs on Linux.
	var cloud []string
	if composers := matching(composerFile); len(composers) > 0 {
		if dependencies(composers, "require", "require-dev")["laravel/framework"] {
			cloud = append(cloud, "Laravel")
		} else {
			cloud = append(cloud, "PHP")
		}
	}
	nativeApp := npm["expo"] || npm["react-native"]
	if npm["react"] && !nativeApp {
		cloud = append(cloud, "React")
	}
	if has(tsconfigFile) {
		cloud = append(cloud, "TypeScript")
	} else if len(npm) > 0 && !npm["react"] && !nativeApp && (!swift || len(dependencies(manifests, "dependencies")) > 0) {
		// In a Swift project, a package.json without runtime dependencies is only tooling.
		cloud = append(cloud, "Node")
	}
	for _, stack := range []struct {
		file *regexp.Regexp
		name string
	}{{goFile, "Go"}, {rustFile, "Rust"}, {pythonFile, "Python"}} {
		if has(stack.file) {
			cloud = append(cloud, stack.name)
		}
	}

	// Apps with a native part: the framework decides, not the ios/ and android/ folders it generates.
	var native, mac []string
	switch {
	case npm["expo"]:
		native = []string{"Expo"}
	case npm["react-native"]:
		native = []string{"React Native"}
	case npm["@capacitor/core"]:
		native = []string{"Capacitor"}
	case has(flutterFile):
		native = []string{"Flutter"}
	default:
		if swift {
			mac = append(mac, "Xcode and Swift")
		}
		if slices.ContainsFunc(matching(gradleFile), func(file string) bool { return fileMatches(file, androidPlugin) }) {
			native = []string{"Android"}
		}
	}
	if has(deviceFile) {
		mac = append(mac, "a connected device")
	}
	if keys := localKeys(dir); len(keys) > 0 {
		more := ""
		if len(keys) > 1 {
			more = ", ..."
		}
		mac = append(mac, "local signing keys ("+keys[0]+more+")")
	}

	portable := slices.Concat(native, cloud)
	if len(mac) > 0 && len(portable) == 0 {
		return verdict{macOnly, "needs " + joined(mac)}
	}
	if len(native) > 0 {
		mac = append([]string{"the simulator or emulator"}, mac...)
	}
	if len(mac) > 0 {
		return verdict{mixed, joined(portable) + ": logic, tests, and API in the cloud; on the Mac, " + joined(mac)}
	}
	if len(portable) == 0 {
		portable = []string{"no stack found"}
	}
	return verdict{inCloud, joined(portable) + ": nothing here needs the Mac"}
}

var (
	scheme   = regexp.MustCompile(`^[a-z+]+://`)
	hostName = regexp.MustCompile(`^[A-Za-z0-9.-]+$`)
)

// remoteHost takes only the host out of a remote URL, which can carry a token. It returns "" when
// what is left doesn't look like a host.
func remoteHost(url string) string {
	if at := strings.LastIndex(url, "@"); at >= 0 {
		url = url[at+1:]
	}
	url = scheme.ReplaceAllString(url, "")
	if end := strings.IndexAny(url, ":/"); end >= 0 {
		url = url[:end]
	}
	if !hostName.MatchString(url) {
		return ""
	}
	return url
}

// onGitHub also accepts github.com-<name>, the usual ~/.ssh/config alias for a second account.
func onGitHub(host string) bool {
	return host == "github.com" || host == "ssh.github.com" || strings.HasPrefix(host, "github.com-")
}

// cloudGaps lists what stands between a repository and a cloud session. The remote's state is the
// last fetched one: this never goes to the network.
func cloudGaps(dir string) []string {
	if !gitOK(dir, "rev-parse", "--git-dir") {
		return []string{"it is not a git repository; the cloud clones it from GitHub"}
	}
	var gaps []string
	gap := func(format string, args ...any) { gaps = append(gaps, fmt.Sprintf(format, args...)) }
	if url, err := git(dir, "remote", "get-url", "origin"); err != nil {
		gap("no 'origin' remote; the cloud clones it from GitHub")
	} else if host := remoteHost(url); host == "" {
		gap("'origin' is not on github.com")
	} else if !onGitHub(host) {
		gap("'origin' is on %s, not on github.com", host)
	}
	branch, err := git(dir, "symbolic-ref", "-q", "--short", "HEAD")
	remote := "refs/remotes/origin/" + branch
	switch {
	case !gitOK(dir, "rev-parse", "-q", "--verify", "HEAD"):
		gap("no commits yet")
	case err != nil:
		gap("no branch checked out (detached HEAD)")
	case !gitOK(dir, "rev-parse", "-q", "--verify", remote):
		gap("branch %s is not on GitHub: git push -u origin %s", branch, branch)
	default:
		if count, _ := git(dir, "rev-list", "--count", remote+"..HEAD"); count != "0" {
			gap("%s commit(s) of %s not on GitHub: git push", count, branch)
		}
	}
	if status, _ := git(dir, "status", "--porcelain"); status != "" {
		gap("%d changed file(s) not committed", len(lines(status)))
	}
	// Of a link, git keeps only the link.
	versionedFile := func(file string) bool { return !isLink(filepath.Join(dir, file)) && versioned(dir, file) }
	absent := slices.DeleteFunc(slices.Clone(cloudFiles), versionedFile)
	if len(absent) > 0 {
		gap("%s not versioned: harness init, then commit", joined(absent))
	} else if settings, err := jsonx.ReadObject(filepath.Join(dir, cloudFiles[0])); err != nil || !hasKey(settings, "attribution") {
		gap("%s has no attribution: harness init, then commit", cloudFiles[0])
	}
	if !versioned(dir, "AGENTS.md") && !versionedFile(".claude/CLAUDE.md") && !versionedFile("CLAUDE.md") {
		gap("no versioned AGENTS.md or CLAUDE.md, so the agent starts without the project's instructions")
	}
	if isFile(filepath.Join(dir, ".env")) && !versioned(dir, ".env") {
		gap(".env stays on this machine: set the variables its tests need in the cloud environment")
	}
	return gaps
}

func hasKey(object *jsonx.Object, key string) bool { _, ok := object.Get(key); return ok }

// projectsIn lists the projects inside a folder: every clone (not its worktrees), and each direct
// subfolder without one. It is empty when the folder holds no clone.
func projectsIn(dir string) []string {
	clones := slices.DeleteFunc(gitFolders(dir, 4), func(path string) bool { return !isDir(filepath.Join(path, ".git")) })
	if len(clones) == 0 {
		return nil
	}
	projects := slices.Clone(clones)
	for _, sub := range children(dir, func(string) bool { return true }) {
		any := func(string) bool { return true }
		// A .git file is a worktree or a submodule: its clone has its own row.
		if !isDir(sub) || len(children(sub, any)) == 0 || isFile(filepath.Join(sub, ".git")) {
			continue
		}
		if !slices.ContainsFunc(clones, func(clone string) bool { return strings.HasPrefix(clone, sub+"/") }) {
			projects = append(projects, sub)
		}
	}
	slices.Sort(projects)
	return slices.Compact(projects)
}

func (a *App) cloud() error {
	if a.sub != "check" {
		return errors.New("usage: harness cloud check [dir]")
	}
	dir, err := a.projectDir()
	if err != nil {
		return err
	}
	if !exists(filepath.Join(dir, ".git")) {
		if projects := projectsIn(dir); len(projects) > 0 {
			a.cloudTable(dir, projects)
			return nil
		}
	}
	if top, err := git(dir, "rev-parse", "--show-toplevel"); err == nil {
		dir = top
	}
	v := a.judge(dir)
	a.say("%s: %s", a.paint(bold, v.result), v.reason)
	if v.result == macOnly {
		return nil
	}
	gaps := cloudGaps(dir)
	if len(gaps) == 0 {
		a.ok(`ready for: claude --cloud "<task>"`)
		return nil
	}
	a.say("Missing before the cloud:")
	for _, gap := range gaps {
		a.skip("%s", gap)
	}
	return nil
}

func (a *App) cloudTable(dir string, projects []string) {
	row := func(cells ...any) string { return fmt.Sprintf("%-9s %-34s %-8s %s", cells...) }
	a.say("%s", a.paint(bold, row("Result", "Project", "Missing", "Reason")))
	for _, project := range projects {
		v, missing := a.judge(project), "-"
		if v.result != macOnly {
			missing = fmt.Sprint(len(cloudGaps(project)))
		}
		a.say("%s", row(v.result, strings.TrimPrefix(project, dir+"/"), missing, v.reason))
	}
	a.say("")
	a.say("What each one is missing: harness cloud check <project>")
}
