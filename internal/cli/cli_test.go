package cli

import (
	"bufio"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"github.com/donmanueldev/momotombo-harness/internal/jsonx"
)

// testApp works in a temporary home and an empty checkout, never in the real ones.
func testApp(t *testing.T) *App {
	t.Helper()
	tmp, err := filepath.EvalSymlinks(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	home := filepath.Join(tmp, "home")
	a := &App{
		Root: filepath.Join(tmp, "harness"), Home: home,
		ClaudeHome: filepath.Join(home, ".claude"), CodexHome: filepath.Join(home, ".codex"), AgentsHome: filepath.Join(home, ".agents"),
		BackupDir: filepath.Join(home, "state/backups"), HeldRoot: filepath.Join(home, "BN"),
		stdin: bufio.NewReader(strings.NewReader("")),
	}
	for _, dir := range []string{a.Root, a.ClaudeHome} {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			t.Fatal(err)
		}
	}
	return a
}

// put writes files under dir from "path", "content" pairs.
func put(t *testing.T, dir string, pairs ...string) {
	t.Helper()
	for i := 0; i < len(pairs); i += 2 {
		if err := writeFile(filepath.Join(dir, pairs[i]), pairs[i+1]); err != nil {
			t.Fatal(err)
		}
	}
}

func text(t *testing.T, path string) string {
	t.Helper()
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

func object(t *testing.T, text string) *jsonx.Object {
	t.Helper()
	o, err := jsonx.ParseObject([]byte(text))
	if err != nil {
		t.Fatal(err)
	}
	return o
}

func TestCombine(t *testing.T) {
	for name, test := range map[string]struct{ current, repo, want string }{
		"repo keys win, the rest keeps its order": {
			`{"z":1,"model":"a","b":{"y":1}}`, `{"model":"b","b":{"x":2}}`,
			`{"z":1,"model":"b","b":{"y":1,"x":2}}`,
		},
		"rules are joined, sorted, and unique": {
			`{"permissions":{"defaultMode":"auto","allow":["C","A"]}}`, `{"permissions":{"allow":["A","B"],"deny":["D"]}}`,
			`{"permissions":{"defaultMode":"auto","allow":["A","B","C"],"deny":["D"]}}`,
		},
		"a retired hook goes away and the others stay": {
			`{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"command":"$HOME/.claude/hooks/guard-bash.sh"},{"command":"rex hook"}]}]}}`, `{}`,
			`{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"command":"rex hook"}]}]}}`,
		},
		"a group and an event left empty go too": {
			`{"hooks":{"Stop":[{"hooks":[{"command":"bash ~/.codex/hooks/quality-gate.sh codex"}]}],"Odd":{"a":1}}}`, `{}`,
			`{"hooks":{"Odd":{"a":1}}}`,
		},
		"another tool's script with the same name stays": {
			`{"hooks":{"Stop":[{"hooks":[{"command":"~/tools/guard-bash.sh"},{"command":"~/.claude/hooks/guard-bash.sh.mine"},{"command":"~/.claude/hooks/my-guard-bash.sh"}]}]}}`, `{}`,
			`{"hooks":{"Stop":[{"hooks":[{"command":"~/tools/guard-bash.sh"},{"command":"~/.claude/hooks/guard-bash.sh.mine"},{"command":"~/.claude/hooks/my-guard-bash.sh"}]}]}}`,
		},
	} {
		if got := jsonx.Format(combine(object(t, test.current), object(t, test.repo)), ""); got != test.want {
			t.Errorf("%s:\n got %s\nwant %s", name, got, test.want)
		}
	}
}

func TestMergeSettingsLeavesAloneWhatItCannotMerge(t *testing.T) {
	for _, content := range []string{`{"a":`, `[]`, `{} {}`, `{"permissions":["A"]}`, `{"permissions":{"allow":"A"}}`} {
		a := testApp(t)
		put(t, a.Root, "settings.json", `{"permissions":{"allow":["B"]}}`)
		put(t, a.ClaudeHome, "settings.json", content)
		dest := filepath.Join(a.ClaudeHome, "settings.json")
		if err := a.mergeSettings(filepath.Join(a.Root, "settings.json"), dest); err != nil {
			t.Fatal(err)
		}
		if got := text(t, dest); got != content || a.backup != nil {
			t.Errorf("%s became %s", content, got)
		}
	}
}

func TestBackupAndUndo(t *testing.T) {
	a := testApp(t)
	put(t, a.Home, ".claude/CLAUDE.md", "mine\n", ".claude/skills/x/SKILL.md", "old\n", "dot/settings.json", "{}\n")
	settings, skill := filepath.Join(a.ClaudeHome, "settings.json"), filepath.Join(a.ClaudeHome, "skills/x")
	if err := os.Symlink("../dot/settings.json", settings); err != nil {
		t.Fatal(err)
	}
	for _, path := range []string{filepath.Join(a.ClaudeHome, "CLAUDE.md"), settings, skill} {
		if err := a.backUp(path); err != nil {
			t.Fatal(err)
		}
		if err := os.RemoveAll(path); err != nil {
			t.Fatal(err)
		}
		if err := os.Symlink("/harness/file", path); err != nil {
			t.Fatal(err)
		}
	}
	for _, dir := range []string{a.BackupDir, a.backup.path} {
		if info, err := os.Stat(dir); err != nil || info.Mode().Perm() != 0o700 {
			t.Errorf("%s: %v %v, want only its owner to read it", dir, info.Mode(), err)
		}
	}

	a.assumeYes = true
	if err := a.undo(); err != nil {
		t.Fatal(err)
	}
	if got := text(t, filepath.Join(a.ClaudeHome, "CLAUDE.md")) + text(t, filepath.Join(skill, "SKILL.md")); got != "mine\nold\n" {
		t.Errorf("restored %q", got)
	}
	if got := readlink(settings); got != "../dot/settings.json" {
		t.Errorf("the settings link is %q", got)
	}
	if err := a.undo(); err == nil {
		t.Error("a restored backup was offered again")
	}
}

func TestUndoRefusesAPathOutsideHome(t *testing.T) {
	for _, item := range []string{"../x", "/etc/x", "a/../../x", ""} {
		a := testApp(t)
		a.assumeYes = true
		put(t, a.BackupDir, "1/manifest.json", `{"items":["`+item+`"]}`)
		if err := a.undo(); err == nil || !strings.Contains(err.Error(), "unsafe path") {
			t.Errorf("%q: %v", item, err)
		}
	}
}

func TestDetectStacks(t *testing.T) {
	for want, files := range map[string][]string{
		"":              {"README.md", ""},
		"laravel react": {"composer.json", `{"require":{"laravel/framework":"^12"}}`, "package.json", `{"devDependencies":{"react":"19"}}`},
		"php":           {"composer.json", `{"require":{"php":"8"}}`},
		"expo":          {"package.json", `{"workspaces":["apps/*"]}`, "apps/m/package.json", `{"dependencies":{"expo":"1","react":"19"}}`},
		"react":         {"package.json", `{}`, "pnpm-workspace.yaml", "packages:\n  - \"apps/*\"\n  - '!old'\n", "apps/web/package.json", `{"dependencies":{"react":"19"}}`},
		"go rust":       {"go.mod", "", "Cargo.toml", ""},
		"android":       {"app/build.gradle.kts", `plugins { id("com.android.application") }`},
		"ios":           {"Package.swift", "platforms: [.iOS(.v17)]"},
	} {
		dir := filepath.Join(t.TempDir(), "with [brackets]")
		put(t, dir, files...)
		if got, _ := detectStacks(dir); strings.Join(got, " ") != want {
			t.Errorf("got %q, want %q", got, want)
		}
	}
	dir := t.TempDir()
	put(t, dir, "package.json", `{"dependencies":{"react-native":"1","react":"19"}}`)
	if got, bare := detectStacks(dir); len(got) != 0 || !bare {
		t.Errorf("bare React Native: got %q, %v", got, bare)
	}
}

func TestJudge(t *testing.T) {
	for _, test := range []struct {
		result, reason string
		files          []string
	}{
		{inCloud, "Laravel, TypeScript", []string{"composer.json", `{"require":{"laravel/framework":"1"}}`, "tsconfig.json", "{}"}},
		{inCloud, "Go", []string{"go.mod", "", "node_modules/x/package.json", `{"dependencies":{"expo":"1"}}`}},
		{inCloud, "no stack found", []string{"README.md", ""}},
		{mixed, "Expo", []string{"package.json", `{"dependencies":{"expo":"1"}}`, "ios/App.swift", ""}},
		{mixed, "TypeScript", []string{"web/tsconfig.json", "{}", "App/Main.swift", ""}},
		{mixed, "Android", []string{"app/build.gradle", "com.android.application"}},
		{mixed, "local signing keys (keys/a.p8, ...)", []string{"go.mod", "", "keys/a.p8", "", "keys/b.p12", ""}},
		{macOnly, "needs Xcode and Swift", []string{"App/Main.swift", "", "package.json", `{"devDependencies":{"husky":"9"}}`}},
		{macOnly, "a connected device", []string{"platformio.ini", ""}},
	} {
		a := testApp(t)
		dir := filepath.Join(a.Home, "app")
		put(t, dir, test.files...)
		if got := a.judge(dir); got.result != test.result || !strings.Contains(got.reason, test.reason) {
			t.Errorf("%v: got %+v", test.files, got)
		}
	}
	a := testApp(t)
	put(t, a.HeldRoot, "app/go.mod", "")
	if err := os.Symlink(filepath.Join(a.HeldRoot, "app"), filepath.Join(a.Home, "alias")); err != nil {
		t.Fatal(err)
	}
	if got := a.judge(filepath.Join(a.Home, "alias")); got.result != macOnly || !strings.Contains(got.reason, "never goes to the cloud") {
		t.Errorf("a linked held folder: got %+v", got)
	}
}

func TestRemoteHostNeverShowsACredential(t *testing.T) {
	for url, want := range map[string]string{
		"git@github.com:me/app.git":           "github.com",
		"https://github.com/me/app":           "github.com",
		"https://me:s3cr@t@gitlab.com/me/app": "gitlab.com",
		"ssh://git@ssh.github.com:443/me/app": "ssh.github.com",
		"github.com-work:me/app":              "github.com-work",
		"https://tok en%/x":                   "",
		"../local/path":                       "..",
		"/srv/git/app":                        "",
	} {
		if got := remoteHost(url); got != want {
			t.Errorf("%s: got %q, want %q", url, got, want)
		}
	}
	for _, host := range []string{"github.company.com", "notgithub.com", "github.com.evil.io"} {
		if onGitHub(host) {
			t.Errorf("%s counts as GitHub", host)
		}
	}
}

func TestHeldDirs(t *testing.T) {
	a := testApp(t)
	put(t, a.Home, "BN/app/.git/HEAD", "", "BN/app/lib/sub/.git", "gitdir: x", "BN/team/api/.git/HEAD", "",
		"BN/app/node_modules/dep/.git/HEAD", "", "BN/notes/todo.md", "", "elsewhere/svc/.git/HEAD", "")
	if err := os.Symlink(filepath.Join(a.Home, "elsewhere"), filepath.Join(a.HeldRoot, "linked")); err != nil {
		t.Fatal(err)
	}
	var got []string
	for _, dir := range a.heldDirs() {
		got = append(got, a.pretty(dir))
	}
	want := []string{"~/BN", "~/BN/app", "~/BN/app/lib", "~/BN/app/lib/sub", "~/BN/linked", "~/BN/linked/svc", "~/BN/team", "~/BN/team/api"}
	if !slices.Equal(got, want) {
		t.Errorf("got  %q\nwant %q", got, want)
	}
}

func TestWriteHeldChangesOnlyItsRules(t *testing.T) {
	a := testApp(t)
	rules := []any{"Bash(git commit:*)", "Bash(git push:*)"}
	file := filepath.Join(a.HeldRoot, localSettings)
	const mine = "{\n  \"env\": {\n    \"A\": \"1\"\n  },\n  \"permissions\": {\n    \"ask\": [\n      \"Mine\"\n    ]\n  }\n}\n"
	for _, before := range []string{mine, ""} {
		if before != "" {
			put(t, a.HeldRoot, localSettings, before)
		} else if err := os.Remove(file); err != nil {
			t.Fatal(err)
		}
		for range 2 {
			if written, err := a.writeHeld(file, rules, true); !written || err != nil {
				t.Fatal(written, err)
			}
		}
		if got := len(askRules(object(t, text(t, file)))); !heldReady(a.HeldRoot, rules) || got > 3 {
			t.Errorf("%d rules after adding them twice", got)
		}
		if _, err := a.writeHeld(file, rules, false); err != nil {
			t.Fatal(err)
		}
		if before == "" {
			if present(file) {
				t.Error("an empty settings file was left behind")
			}
		} else if got := text(t, file); got != before {
			t.Errorf("removing the rules left:\n%s", got)
		}
	}
}

func TestIndentation(t *testing.T) {
	for text, want := range map[string]string{"{\n\t\"a\": 1\n}": "\t", "{\n    \"a\": 1\n}": "    ", `{"a":1}`: "  ", "": "  "} {
		if got := indentation(text); got != want {
			t.Errorf("%q: got %q", text, got)
		}
	}
}

func TestSuitesFor(t *testing.T) {
	for path, want := range map[string]string{
		"tests/init.bats":                               "tests/init.bats",
		"tests/evals/run.sh":                            "tests/evals.bats",
		"skills/demo/SKILL.md":                          "tests/harness.bats",
		".claude/rules/cloud.md":                        "tests/cloud.bats",
		"skills/momotombo-mode/playbooks/heavy-work.md": "tests/cloud.bats tests/harness.bats",
		"global/codex/rules/x.rules":                    "tests/codex.bats",
		"global/claude/settings.json":                   "tests/harness.bats",
		"bin/harness":                                   "tests/cloud.bats tests/harness.bats tests/init.bats",
		"internal/cli/run.go":                           "tests/cloud.bats tests/harness.bats tests/init.bats",
		"internal/cli/cli_test.go":                      "",
		"project/claude/settings.json":                  "tests/cloud.bats",
		"project/held-settings.json":                    "tests/harness.bats",
		"project/docs/x.md":                             "tests/init.bats",
		"README.md":                                     "",
	} {
		if got := strings.Join(suitesFor(path), " "); got != want {
			t.Errorf("%s: got %q, want %q", path, got, want)
		}
	}
}

func TestRoutingRows(t *testing.T) {
	const doc = "| Code | Claude |\n|---|---|\n| `no` | haiku | x |\n\n" +
		"| Agent | Claude | Codex | For |\n|---|---|---|---|\n| `git-ops` | haiku | gpt, low | see `other` |\n| none | a | b | c |\n\ntext\n| `late` | a | b | c |\n"
	if got, want := routingRows(doc), []route{{"git-ops", "haiku", "gpt, low"}}; !slices.Equal(got, want) {
		t.Errorf("got %v, want %v", got, want)
	}
}

func TestDocument(t *testing.T) {
	path := filepath.Join(t.TempDir(), "a.md")
	put(t, filepath.Dir(path), "a.md", "---\nname: a\nskills:\n  - one\n  - two\nmodel: haiku\n---\n\nBody\n---\nMore\n")
	front, body := document(path)
	if field(front, "name") != "a" || field(front, "model") != "haiku" || strings.Join(preloadedSkills(front), " ") != "one two" {
		t.Errorf("front: %q", front)
	}
	if body != "Body\n---\nMore\n" {
		t.Errorf("body: %q", body)
	}
}

func TestParse(t *testing.T) {
	a := testApp(t)
	if command, err := a.parse("init", []string{"-n", "dir", "--stack", "go,rust", "--no-codely"}); err != nil || command != "init" {
		t.Fatal(command, err)
	}
	if !a.dryRun || a.dir != "dir" || a.stacks != "go,rust" || !a.noCodely {
		t.Errorf("options: %+v", a)
	}
	for _, line := range []string{"install --apply", "install x", "init a b", "init --stack", "hold --nope", "cloud check a b"} {
		words := strings.Fields(line)
		if _, err := testApp(t).parse(words[0], words[1:]); err == nil {
			t.Errorf("%q was accepted", line)
		}
	}
	if command, _ := testApp(t).parse("install", []string{"--help"}); command != "help" {
		t.Errorf("--help ran %q", command)
	}
}

func TestCloudGaps(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("GIT_CONFIG_GLOBAL", os.DevNull)
	run := func(args ...string) {
		t.Helper()
		if out, err := exec.Command("git", append([]string{"-C", dir, "-c", "user.name=T", "-c", "user.email=t@example.com"}, args...)...).CombinedOutput(); err != nil {
			t.Fatalf("git %v: %s", args, out)
		}
	}
	run("init", "-q", "-b", "main")
	run("remote", "add", "origin", "git@github.com:me/app.git")
	put(t, dir, cloudFiles[0], `{"attribution":{}}`, cloudFiles[1], "rules", "AGENTS.md", "x")
	run("add", "-A")
	run("commit", "-qm", "x")
	run("update-ref", "refs/remotes/origin/main", "HEAD")
	if gaps := cloudGaps(dir); len(gaps) != 0 {
		t.Errorf("a ready project misses %q", gaps)
	}
	put(t, dir, "new.go", "", ".env", "A=1")
	run("add", "new.go")
	run("commit", "-qm", "y")
	if got := strings.Join(cloudGaps(dir), "\n"); !strings.Contains(got, "1 commit(s) of main not on GitHub") || !strings.Contains(got, ".env stays on this machine") {
		t.Errorf("got %q", got)
	}
}
