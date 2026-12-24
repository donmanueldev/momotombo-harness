package cli

import (
	"io/fs"
	"os"
	"path"
	"path/filepath"
	"regexp"
	"slices"
	"strings"

	"github.com/donmanueldev/momotombo-harness/internal/jsonx"
)

var knownStacks = []string{"laravel", "php", "react", "expo", "go", "rust", "android", "ios"}

// stackDocs are the docs/ seeds for the given stacks.
func stackDocs(stacks []string) []string {
	docs := []string{"docs/documentation.md"}
	if slices.Contains(stacks, "laravel") {
		docs = append(docs,
			"docs/backend/thin-controllers-and-actions.md",
			"docs/backend/laravel-layers.md",
			"docs/database/postgres-migrations.md",
			"docs/frontend/inertia-forms-and-states.md",
			"docs/frontend/react-structure.md",
			"docs/frontend/tailwind-and-responsive.md")
	}
	if slices.Contains(stacks, "expo") {
		docs = append(docs,
			"docs/mobile/expo-router-screens.md",
			"docs/mobile/native-config-and-permissions.md",
			"docs/mobile/server-and-client-state.md",
			"docs/mobile/secure-storage-and-api.md")
	}
	return docs
}

var workspaceLine = regexp.MustCompile(`(?m)^\s*-\s*["']?([^"'!#\n]*?)["']?\s*$`)

// packageJSONs lists a project's package.json files: the root one, then every workspace package
// (pnpm-workspace.yaml or the "workspaces" field), so a monorepo's app dependencies count.
func packageJSONs(dir string) []string {
	root := filepath.Join(dir, "package.json")
	if !isFile(root) {
		return nil
	}
	var patterns []string
	if data, err := os.ReadFile(filepath.Join(dir, "pnpm-workspace.yaml")); err == nil {
		for _, match := range workspaceLine.FindAllStringSubmatch(string(data), -1) {
			patterns = append(patterns, match[1])
		}
	}
	if manifest, err := jsonx.ReadObject(root); err == nil {
		workspaces := manifest.Array("workspaces")
		if object := manifest.Object("workspaces"); object != nil {
			workspaces = object.Array("packages")
		}
		for _, value := range workspaces {
			if pattern, ok := value.(string); ok {
				patterns = append(patterns, pattern)
			}
		}
	}
	var found []string
	for _, pattern := range patterns {
		// Globbed inside the project, so brackets in the project's own path are not a pattern.
		matches, _ := fs.Glob(os.DirFS(dir), path.Join(pattern, "package.json"))
		for _, match := range matches {
			found = append(found, filepath.Join(dir, match))
		}
	}
	slices.Sort(found)
	return append([]string{root}, slices.Compact(found)...)
}

// dependencies joins the names under the given keys of every manifest. Unreadable files don't count.
func dependencies(files []string, keys ...string) map[string]bool {
	names := map[string]bool{}
	for _, file := range files {
		manifest, err := jsonx.ReadObject(file)
		if err != nil {
			continue
		}
		for _, key := range keys {
			if section := manifest.Object(key); section != nil {
				for _, name := range section.Keys() {
					names[name] = true
				}
			}
		}
	}
	return names
}

func npmDependencies(files []string) map[string]bool {
	return dependencies(files, "dependencies", "devDependencies")
}

var (
	androidPlugin = regexp.MustCompile(`com\.android|android\.(application|library)`)
	iosPackage    = regexp.MustCompile(`\.iOS\(`)
)

func fileMatches(path string, pattern *regexp.Regexp) bool {
	data, err := os.ReadFile(path)
	return err == nil && pattern.Match(data)
}

// detectStacks also says when it found a bare React Native app, which has no stack of its own.
func detectStacks(dir string) (stacks []string, bareReactNative bool) {
	at := func(name string) string { return filepath.Join(dir, name) }
	if composer := at("composer.json"); isFile(composer) {
		if dependencies([]string{composer}, "require", "require-dev")["laravel/framework"] {
			stacks = append(stacks, "laravel")
		} else {
			stacks = append(stacks, "php")
		}
	}
	switch deps := npmDependencies(packageJSONs(dir)); {
	case deps["expo"]:
		stacks = append(stacks, "expo")
	case deps["react-native"]:
		bareReactNative = true
	case deps["react"]:
		stacks = append(stacks, "react")
	}
	if isFile(at("go.mod")) {
		stacks = append(stacks, "go")
	}
	if isFile(at("Cargo.toml")) {
		stacks = append(stacks, "rust")
	}
	gradle := func(name string) bool { return strings.HasPrefix(name, "build.gradle") }
	builds := slices.Concat(children(dir, gradle), children(at("app"), gradle), []string{at("gradle/libs.versions.toml")})
	if slices.ContainsFunc(builds, func(file string) bool { return fileMatches(file, androidPlugin) }) {
		stacks = append(stacks, "android")
	}
	xcode := children(dir, func(name string) bool {
		return strings.HasSuffix(name, ".xcodeproj") || strings.HasSuffix(name, ".xcworkspace")
	})
	if len(xcode) > 0 || fileMatches(at("Package.swift"), iosPackage) {
		stacks = append(stacks, "ios")
	}
	return stacks, bareReactNative
}

var (
	heading     = regexp.MustCompile(`(?m)^# (.*)$`)
	leadingIcon = regexp.MustCompile(`^[^A-Za-z]* `)
)

// docsMap links every doc in docs/, by its title.
func docsMap(dir string) []string {
	var files []string
	_ = filepath.WalkDir(filepath.Join(dir, "docs"), func(file string, entry fs.DirEntry, err error) error {
		if err == nil && !entry.IsDir() && strings.HasSuffix(file, ".md") {
			rel, _ := filepath.Rel(dir, file)
			files = append(files, rel)
		}
		return nil
	})
	slices.Sort(files)
	var entries []string
	for _, file := range files {
		data, _ := os.ReadFile(filepath.Join(dir, file))
		title := ""
		if match := heading.FindSubmatch(data); match != nil {
			title = leadingIcon.ReplaceAllString(strings.TrimSuffix(string(match[1]), "\r"), "")
		}
		if title == "" {
			title = stem(file)
		}
		entries = append(entries, "- ["+title+"]("+strings.ReplaceAll(file, " ", "%20")+")")
	}
	return entries
}

// checkCommands returns the project's check scripts (or the named script, such as check:fast) as
// commands: composer's, then package.json's.
func checkCommands(dir, script string) []string {
	has := func(manifest string) bool {
		object, err := jsonx.ReadObject(filepath.Join(dir, manifest))
		if err != nil {
			return false
		}
		scripts := object.Object("scripts")
		return scripts != nil && scripts.Truthy(script)
	}
	var commands []string
	if has("composer.json") {
		commands = append(commands, "composer "+script)
	}
	if has("package.json") {
		runner := "npm run"
		for _, lock := range []struct{ file, runner string }{
			{"bun.lock", "bun run"}, {"bun.lockb", "bun run"}, {"pnpm-lock.yaml", "pnpm run"}, {"yarn.lock", "yarn run"},
		} {
			if isFile(filepath.Join(dir, lock.file)) {
				runner = lock.runner
				break
			}
		}
		commands = append(commands, runner+" "+script)
	}
	return commands
}

func checkLine(dir, script string) string { return strings.Join(checkCommands(dir, script), " && ") }

func renderAgentsMD(dir string, stacks []string) string {
	var b strings.Builder
	add := func(lines ...string) { b.WriteString(strings.Join(lines, "\n") + "\n") }

	add("# "+filepath.Base(dir), "", "## Commands", "")
	if check := checkLine(dir, "check"); check != "" {
		add("**Check:** `" + check + "` runs every check (tests, types, lint, format). Run it once, before the PR.")
	} else {
		add("**Check:** TODO: add one `check` script (in composer.json or package.json) that runs the tests, types, lint, and format, and name it here. Agents run it once, before the PR.")
	}
	add("")
	if fast := checkLine(dir, "check:fast"); fast != "" {
		add("**Fast check:** `" + fast + "` runs the analysis and tests for what changed. Run it while working.")
	} else {
		add("**Fast check:** TODO: name the quick check from this stack's kitchen (momotombo-mode), written as a command in backticks.")
	}
	add("", "The individual commands. Keep them in sync with the real scripts.", "", "```bash")
	laravel, expo := slices.Contains(stacks, "laravel"), slices.Contains(stacks, "expo")
	if laravel {
		add("composer install && npm install   # dependencies",
			"docker compose up -d              # local services (PostgreSQL)",
			"composer run dev                  # app, queue, and Vite",
			"php artisan test                  # Pest / PHPUnit",
			"vendor/bin/pint                   # PHP format",
			"npm run types && npm run lint     # TypeScript and ESLint (check package.json)")
	}
	if expo {
		add("npm install                       # dependencies",
			"npx expo start                    # dev server",
			"npx tsc --noEmit                  # typecheck",
			"npx expo lint                     # lint",
			"npm test                          # unit tests (check package.json)")
	}
	if !laravel && !expo {
		add("# TODO: install, run, test, lint, and format commands (see the stack's kitchen in momotombo-mode)")
	}
	add("```")
	if manifest, err := jsonx.ReadObject(filepath.Join(dir, "package.json")); err == nil {
		if scripts := manifest.Object("scripts"); scripts != nil && scripts.Len() > 0 {
			names := scripts.Keys()
			slices.Sort(names)
			add("", "package.json scripts: `"+strings.Join(names, "`, `")+"`.")
		}
	}
	add("", "## Architecture", "",
		"<!-- TODO: 3 to 6 bullets. What the app does, the main folders and what lives in each, and any rule an agent can't infer from the code. -->",
		"", "## Workflow", "")
	boost := isFile(filepath.Join(dir, "boost.json"))
	if boost {
		add("- When you are corrected on a convention, record it with Laravel Boost's `record-rule` tool (`.ai/rules/`).")
	} else {
		add("- When you are corrected on a convention, run `create-rule` so it becomes a lint rule or test with a short doc in `docs/`, or only the doc when no rule can check it.")
	}
	add("- Commits and PR titles are English Conventional Commits (`type(scope): summary`); PR descriptions are in Spanish. On the user's machine, the `git-conventions` skill has the full format.",
		"", "## Documentation", "",
		"Conventions with good and bad examples live in `docs/`. Read **only** the docs relevant to your task:", "")
	if boost {
		add("The docs map lives in `.ai/guidelines/docs-map.md`. Laravel Boost adds it to this file.")
	} else {
		for _, entry := range docsMap(dir) {
			add(entry)
		}
	}
	return b.String()
}

func boostDocsMap(entries []string) string {
	return "# Docs map\n\n" +
		"Project conventions live in `docs/`. Before writing code, read only the docs that apply to the task:\n\n" +
		strings.Join(entries, "\n") + "\n\n" +
		"When the user corrects a convention that no lint rule, test, or type can catch, record it with Boost's `record-rule` tool.\n"
}
