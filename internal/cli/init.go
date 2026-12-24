package cli

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"

	"github.com/donmanueldev/momotombo-harness/internal/jsonx"
)

const boostUpdate = "(then run: php artisan boost:update --no-discover --ignore-skills)"

// projectDir resolves the folder argument.
func (a *App) projectDir() (string, error) {
	dir := a.dir
	if dir == "" {
		dir = "."
	}
	if !isDir(dir) {
		return "", fmt.Errorf("no such directory: %s", dir)
	}
	return physical(dir)
}

func (a *App) initProject() error {
	dir, err := a.projectDir()
	if err != nil {
		return err
	}
	if dir == a.Root {
		return errors.New("run init inside a product repository, not the harness itself")
	}
	if !gitOK(dir, "rev-parse", "--git-dir") {
		a.warn("%s is not a git repository", a.pretty(dir))
	}
	stacks := strings.Fields(strings.ReplaceAll(a.stacks, ",", " "))
	if len(stacks) == 0 {
		var bareReactNative bool
		stacks, bareReactNative = detectStacks(dir)
		if bareReactNative {
			fmt.Fprintln(os.Stderr, a.paint(yellow, "⚠")+" bare React Native app (no Expo): no web 'react' stack picked; follow the android and ios kitchens and the expo rules that apply, or pass --stack")
		}
	}
	for _, stack := range stacks {
		if !slices.Contains(knownStacks, stack) {
			return fmt.Errorf("unknown stack '%s' (use %s)", stack, joined(knownStacks))
		}
	}
	if a.dryRun {
		a.say("%s", a.paint(bold, "Dry run: nothing will change"))
	}
	label := strings.Join(stacks, " ")
	if label == "" {
		label = "none detected; pass --stack " + strings.Join(knownStacks, ",")
	}
	a.say("Setting up %s (stack: %s)", a.pretty(dir), label)
	a.say("")

	for _, step := range []func(string, []string) error{
		a.addSeeds, a.addBoostGuidelines, a.addAgentsMD, a.linkClaudeMD, a.addCodelySkill, a.addStackSkills, a.addCloudFiles,
	} {
		if err := step(dir, stacks); err != nil {
			return err
		}
	}

	a.say("")
	if a.dryRun {
		a.say("Run without --dry-run to apply.")
		return nil
	}
	a.say("Next:")
	a.say("  1. Fill in the Architecture section of AGENTS.md and check its Commands.")
	a.say("  2. Review the seeded docs/ and delete what doesn't apply.")
	if len(stacks) > 0 {
		a.say("  3. Ask the agent to set up the kitchen (momotombo-mode, setup-kitchen) for: %s.", strings.Join(stacks, " "))
	}
	a.say("  4. Commit the harness files.")
	return nil
}

// add copies a file of project/ into the project, or says that it would. Callers check with present,
// not exists: writing to a broken link would create its target, maybe outside the project.
func (a *App) add(src, dir, file, note string) error {
	if a.dryRun {
		a.dry("would add %s", file)
		return nil
	}
	dest := filepath.Join(dir, file)
	if err := os.MkdirAll(filepath.Dir(dest), 0o755); err != nil {
		return err
	}
	if err := copyPath(filepath.Join(a.Root, "project", src), dest); err != nil {
		return err
	}
	a.ok("%s%s", file, note)
	return nil
}

// addSeeds copies the docs/ seeds and the stack's lint and analysis config that the project lacks.
// Installing those tools adds dependencies, so the agent does it with the user (setup-kitchen).
func (a *App) addSeeds(dir string, stacks []string) error {
	for _, file := range stackDocs(stacks) {
		if !present(filepath.Join(dir, file)) {
			if err := a.add(file, dir, file, ""); err != nil {
				return err
			}
		}
	}
	for _, stack := range stacks {
		for _, src := range filesWithSuffix(filepath.Join(a.Root, "project/stacks", stack), "") {
			file := filepath.Base(src)
			if present(filepath.Join(dir, file)) {
				a.skip("%s exists (kept)", file)
				continue
			}
			if err := a.add(filepath.Join("stacks", stack, file), dir, file, ""); err != nil {
				return err
			}
		}
	}
	return nil
}

// addBoostGuidelines writes the docs map where Laravel Boost keeps it: Boost regenerates AGENTS.md
// (often gitignored) and includes .ai/guidelines/*.md in it.
func (a *App) addBoostGuidelines(dir string, _ []string) error {
	if !isFile(filepath.Join(dir, "boost.json")) {
		return nil
	}
	const docs, deps = ".ai/guidelines/docs-map.md", ".ai/guidelines/dependencies.md"
	switch entries := docsMap(dir); {
	case present(filepath.Join(dir, docs)):
		a.skip("%s exists (kept; add new docs to it by hand)", docs)
	case a.dryRun:
		a.dry("would write %s (Boost adds it to AGENTS.md)", docs)
	case len(entries) == 0:
		a.warn("no docs/ to map yet; re-run harness init after adding some")
	default:
		if err := writeFile(filepath.Join(dir, docs), boostDocsMap(entries)); err != nil {
			return err
		}
		a.ok("%s %s", docs, boostUpdate)
	}
	switch {
	case present(filepath.Join(dir, deps)):
		a.skip("%s exists (kept)", deps)
	case a.dryRun:
		a.dry("would write %s (the install criteria override Boost's dependency line)", deps)
	default:
		return a.add("boost/dependencies.md", dir, deps, " "+boostUpdate)
	}
	return nil
}

func (a *App) addAgentsMD(dir string, stacks []string) error {
	path := filepath.Join(dir, "AGENTS.md")
	check := checkLine(dir, "check")
	switch {
	case present(path):
		if !isFile(filepath.Join(dir, "boost.json")) {
			if a.dryRun {
				a.skip("AGENTS.md exists (kept). Make sure its docs map lists these existing docs, plus any added above:")
			} else {
				a.skip("AGENTS.md exists (kept). Make sure its docs map lists:")
			}
			for _, entry := range docsMap(dir) {
				a.say("    %s", entry)
			}
		}
		if !namesCommands(dir, checkCommands(dir, "check")) {
			a.warn("AGENTS.md doesn't name the check command. Add: **Check:** `%s` runs every check. Run it before reporting any work as done. (With Boost, put it in .ai/guidelines/: Boost regenerates AGENTS.md.)", check)
		}
	case a.dryRun:
		a.dry("would create AGENTS.md")
	default:
		if err := writeFile(path, renderAgentsMD(dir, stacks)); err != nil {
			return err
		}
		a.ok("AGENTS.md (fill in the Architecture section)")
	}
	if check == "" {
		a.warn("no 'check' script. Add one (composer.json or package.json) that runs the tests, types, lint, and format, and name it in AGENTS.md.")
	}
	return nil
}

// namesCommands looks for each whole command, so `npm run check:ci` and `pnpm run check` don't
// count for `npm run check`.
func namesCommands(dir string, commands []string) bool {
	var text strings.Builder
	for _, file := range append([]string{filepath.Join(dir, "AGENTS.md")}, filesWithSuffix(filepath.Join(dir, ".ai/guidelines"), ".md")...) {
		data, _ := os.ReadFile(file)
		text.Write(data)
		text.WriteString("\n")
	}
	for _, command := range commands {
		if !regexp.MustCompile(`(?m)(^|[^[:alnum:]_-])` + regexp.QuoteMeta(command) + `([^[:alnum:]:_-]|$)`).MatchString(text.String()) {
			return false
		}
	}
	return true
}

func (a *App) linkClaudeMD(dir string, stacks []string) error {
	path := filepath.Join(dir, "CLAUDE.md")
	switch target := readlink(path); {
	case target == "AGENTS.md":
	case target != "":
		a.warn("CLAUDE.md links to %s, not AGENTS.md (kept). Merge what it holds into AGENTS.md, then run: ln -sfn AGENTS.md CLAUDE.md", target)
	case exists(path):
		a.warn("CLAUDE.md exists as its own file. Merge it into AGENTS.md, then replace it with: ln -s AGENTS.md CLAUDE.md")
	case a.dryRun:
		a.dry("would link CLAUDE.md -> AGENTS.md")
	default:
		if err := os.Symlink("AGENTS.md", path); err != nil {
			return err
		}
		a.ok("CLAUDE.md -> AGENTS.md")
	}
	// Laravel's conventions, skills, and docs come from Laravel Boost, which also records project rules.
	if slices.Contains(stacks, "laravel") && !isFile(filepath.Join(dir, "boost.json")) {
		a.warn("Laravel Boost is not installed. Add it: composer require laravel/boost --dev && php artisan boost:install (its skills, MCP tools, and record-rule own the Laravel conventions)")
	}
	return nil
}

// addCodelySkill installs create-rule by reference (its source is recorded in skills-lock.json).
// With Boost, its record-rule tool records conventions instead.
func (a *App) addCodelySkill(dir string, _ []string) error {
	codely := pack{repo: "CodelyTV/agent-harness", skills: []string{"create-rule"}}
	names := strings.Join(codely.skills, " ")
	have := isFile(filepath.Join(dir, ".agents/skills/create-rule/SKILL.md"))
	if a.noCodely || have || isFile(filepath.Join(dir, "boost.json")) {
		return nil
	}
	if !installed("npx") {
		a.warn("npx not found; Codely skills skipped (install Node, then re-run harness init)")
		return nil
	}
	if a.dryRun {
		a.dry("would run: npx skills add %s (%s)", codely.repo, names)
		return nil
	}
	out, err := addSkills(dir, codely)
	switch {
	case err == nil:
		a.ok("Codely skills: %s", names)
	case strings.Contains(out, "SKILLS_NO_MATCHING_SKILLS"):
		a.warn("%s no longer has %s (renamed or removed upstream); update the harness, then re-run harness init", codely.repo, names)
	default:
		a.warn("Codely skills failed to install (network?); re-run harness init later")
	}
	return nil
}

// addStackSkills installs the skills and plugins of the project's stacks in the project, for the
// whole team.
func (a *App) addStackSkills(dir string, stacks []string) error {
	for _, p := range readPacks(filepath.Join(a.Root, "project/skill-packs.txt"), true) {
		if !slices.Contains(stacks, p.stack) {
			continue
		}
		p.skills = slices.DeleteFunc(p.skills, func(skill string) bool {
			return isFile(filepath.Join(dir, ".agents/skills", skill, "SKILL.md"))
		})
		names := strings.Join(p.skills, " ")
		switch {
		case len(p.skills) == 0:
		case a.dryRun:
			a.dry("would add %s skills: %s", p.stack, names)
		case !installed("npx"):
			a.warn("npx not found; skipped %s skills: %s", p.stack, names)
		default:
			if _, err := addSkills(dir, p); err != nil {
				a.warn("%s skills failed to install (network?): %s; re-run harness init later", p.stack, names)
			} else {
				a.ok("%s skills: %s", p.stack, names)
			}
		}
	}
	if !slices.Contains(stacks, "expo") {
		return nil
	}
	if a.dryRun {
		a.dry("would install the Claude plugins expo and skills@swmansion in the project")
		return nil
	}
	if !installed("claude") {
		a.skip("Claude Code not found; its Expo plugins were skipped")
		return nil
	}
	// Committing the plugin only enables it; each clone installs it once, so this runs every time.
	for _, args := range [][]string{
		{"marketplace", "add", "software-mansion-labs/skills"},
		{"install", "skills@swmansion"},
		{"install", "expo@claude-plugins-official"},
	} {
		if _, err := run(dir, "claude", slices.Concat([]string{"plugin"}, args, []string{"--scope", "project"})...); err != nil {
			a.warn("the Expo plugins failed to install (network?); re-run harness init later")
			return nil
		}
	}
	a.ok("Claude plugins for Expo (.claude/settings.json)")
	return nil
}

// cloudFiles are what a cloud session needs from the project: it never sees ~/.claude.
var cloudFiles = []string{".claude/settings.json", ".claude/rules/cloud.md"}

// addCloudFiles adds them. What the project already has wins.
func (a *App) addCloudFiles(dir string, _ []string) error {
	if a.held(dir) {
		a.skip("%s repository: no cloud files", a.pretty(a.HeldRoot))
		return nil
	}
	// A link can lead out of the repository, even to ~/.claude: never write through one.
	for _, folder := range []string{".claude", ".claude/rules"} {
		if path := filepath.Join(dir, folder); isLink(path) || (present(path) && !isDir(path)) {
			a.warn("%s is not a plain folder (kept), so the cloud files were not added", folder)
			return nil
		}
	}
	settings, rules := cloudFiles[0], cloudFiles[1]
	switch path := filepath.Join(dir, settings); {
	case isLink(path):
		a.warn("%s is a symlink (kept). Replace it with a file, then re-run harness init", settings)
	case !exists(path):
		if err := a.add("claude/settings.json", dir, settings, ""); err != nil {
			return err
		}
	default:
		if err := a.addAttribution(path, settings); err != nil {
			return err
		}
	}
	if !present(filepath.Join(dir, rules)) {
		if err := a.add("claude/rules/cloud.md", dir, rules, ""); err != nil {
			return err
		}
	}
	for _, file := range cloudFiles {
		if gitOK(dir, "check-ignore", "-q", file) {
			a.warn("%s is git-ignored, so the cloud won't see it. Allow it in .gitignore", file)
		}
	}
	return nil
}

func (a *App) addAttribution(path, name string) error {
	seed, err := jsonx.ReadObject(filepath.Join(a.Root, "project/claude/settings.json"))
	if err != nil {
		return err
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	current, err := jsonx.ParseObject(data)
	if errors.Is(err, jsonx.ErrEmpty) {
		current, err = jsonx.NewObject(), nil
	}
	if err != nil || (current.Truthy("attribution") && current.Object("attribution") == nil) {
		only := jsonx.NewObject()
		only.Set("attribution", seed.Object("attribution"))
		a.warn("%s is not a JSON object with an attribution object (kept). Add by hand: %s", name, jsonx.Format(only, ""))
		return nil
	}
	attribution := seed.Object("attribution")
	if mine := current.Object("attribution"); mine != nil {
		attribution = jsonx.Merge(attribution, mine)
	}
	if mine, _ := current.Get("attribution"); jsonx.Equal(mine, attribution) {
		return nil
	}
	if a.dryRun {
		a.dry("would add attribution to %s", name)
		return nil
	}
	current.Set("attribution", attribution)
	if err := writeFile(path, jsonx.Format(current, indentation(string(data)))+"\n"); err != nil {
		return err
	}
	a.ok("%s (attribution added)", name)
	return nil
}

var firstIndent = regexp.MustCompile(`(?m)^([ \t]+)"`)

// indentation finds the one a file uses, so its diff shows only what was added.
func indentation(text string) string {
	if match := firstIndent.FindStringSubmatch(text); match != nil {
		return match[1]
	}
	return "  "
}
