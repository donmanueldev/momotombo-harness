package cli

import (
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"strings"

	"github.com/donmanueldev/momotombo-harness/internal/jsonx"
)

var (
	skillVersion = regexp.MustCompile(`^  version: (\d+\.\d+\.\d+|"\d+\.\d+\.\d+")$`)
	modelName    = regexp.MustCompile(`^(haiku|sonnet|opus|fable|inherit|claude-[a-z0-9.-]+)$`)
	modeFile     = regexp.MustCompile(`(playbooks|principles|kitchens)/[a-z0-9-]+\.md`)
	agentCell    = regexp.MustCompile("^`([a-z][a-z0-9-]*)`$")
)

// problems counts what validate reports.
type problems struct {
	app   *App
	count int
}

func (p *problems) add(format string, args ...any) {
	p.app.fail(format, args...)
	p.count++
}

func (a *App) validate() error {
	p := &problems{app: a}
	a.validateSkills(p)
	a.validateMode(p)
	a.validateAgents(p)
	a.validateRouting(p)
	a.validateFiles(p)
	if p.count > 0 {
		a.say("%d problem(s)", p.count)
		return errFailed
	}
	a.ok("harness valid")
	return nil
}

func hasVersion(front []string) bool {
	inMetadata := false
	for _, line := range front {
		switch {
		case strings.HasPrefix(line, "metadata:"):
			inMetadata = true
		case !strings.HasPrefix(line, " ") && line != "":
			inMetadata = false
		case inMetadata && skillVersion.MatchString(line):
			return true
		}
	}
	return false
}

// userOnly is true for a skill that Claude can't start by itself.
func (a *App) userOnly(skill string) bool {
	front, _ := document(filepath.Join(a.Root, "skills", skill, "SKILL.md"))
	return slices.Contains(front, "disable-model-invocation: true")
}

func (a *App) validateSkills(p *problems) {
	for _, dir := range a.skills() {
		name := filepath.Base(dir)
		file := filepath.Join(dir, "SKILL.md")
		if !isFile(file) {
			p.add("skills/%s: missing SKILL.md", name)
			continue
		}
		front, _ := document(file)
		if field(front, "name") != name {
			p.add("skills/%s: frontmatter 'name' must be '%s'", name, name)
		}
		for _, key := range []string{"description", "license"} {
			if field(front, key) == "" {
				p.add("skills/%s: missing '%s'", name, key)
			}
		}
		if !hasVersion(front) {
			p.add("skills/%s: missing 'metadata.version' (semver)", name)
		}
		if a.userOnly(name) {
			data, _ := os.ReadFile(filepath.Join(dir, "agents/openai.yaml"))
			if !slices.Contains(lines(string(data)), "  allow_implicit_invocation: false") {
				p.add("skills/%s: only the user starts it in Claude; say the same for Codex in agents/openai.yaml", name)
			}
		}
	}
}

// validateMode checks that momotombo-mode's SKILL.md lists every file it ships, and names no other.
func (a *App) validateMode(p *problems) {
	mode := filepath.Join(a.Root, "skills/momotombo-mode")
	skill, err := os.ReadFile(filepath.Join(mode, "SKILL.md"))
	if err != nil {
		return
	}
	named := modeFile.FindAllString(string(skill), -1)
	for _, playbook := range filesWithSuffix(filepath.Join(mode, "playbooks"), ".md") {
		data, _ := os.ReadFile(playbook)
		named = append(named, modeFile.FindAllString(string(data), -1)...)
	}
	slices.Sort(named)
	for _, ref := range slices.Compact(named) {
		if !isFile(filepath.Join(mode, ref)) {
			p.add("skills/momotombo-mode: names %s, which doesn't exist", ref)
		}
	}
	for _, folder := range []string{"playbooks", "principles", "kitchens"} {
		for _, file := range filesWithSuffix(filepath.Join(mode, folder), ".md") {
			if ref := folder + "/" + filepath.Base(file); !strings.Contains(string(skill), ref) {
				p.add("skills/momotombo-mode: %s is not listed in SKILL.md", ref)
			}
		}
	}
}

func (a *App) validateAgents(p *problems) {
	for _, file := range a.claudeAgents() {
		name := stem(file)
		front, _ := document(file)
		if field(front, "name") != name {
			p.add("claude agent %s: 'name' must match the file name", name)
		}
		if field(front, "description") == "" {
			p.add("claude agent %s: missing 'description'", name)
		}
		if !modelName.MatchString(field(front, "model")) {
			p.add("claude agent %s: 'model' must be haiku, sonnet, opus, fable, inherit, or a claude-* id", name)
		}
		for _, skill := range preloadedSkills(front) {
			if !isFile(filepath.Join(a.Root, "skills", skill, "SKILL.md")) {
				p.add("claude agent %s: preloads missing skill '%s'", name, skill)
			}
			// Claude Code can't preload a skill only the user may start: the agent would run without it.
			if a.userOnly(skill) {
				p.add("claude agent %s: preloads '%s', which has disable-model-invocation", name, skill)
			}
		}
	}
	for _, file := range a.codexAgentFiles() {
		name := stem(file)
		data, _ := os.ReadFile(file)
		text := string(data)
		if !slices.Contains(lines(text), `name = "`+name+`"`) {
			p.add("codex agent %s: 'name' must match the file name", name)
		}
		if !strings.Contains("\n"+text, "\n"+`description = "`) {
			p.add("codex agent %s: missing 'description'", name)
		}
		if !strings.Contains("\n"+text, "\ndeveloper_instructions = ") {
			p.add("codex agent %s: missing 'developer_instructions'", name)
		}
		source := filepath.Join(a.Root, "global/claude/agents", name+".md")
		if !isFile(source) {
			p.add("codex agent %s: no matching global/claude/agents/%s.md", name, name)
		} else if strings.TrimRight(a.codexAgent(source), "\n") != strings.TrimRight(text, "\n") {
			p.add("codex agent %s: out of sync with its Claude agent (run: harness codex-agents)", name)
		}
	}
	for _, file := range a.claudeAgents() {
		if !isFile(a.codexAgentFile(stem(file))) {
			p.add("claude agent %s: missing Codex twin (run: harness codex-agents)", stem(file))
		}
	}
}

type route struct{ agent, claude, codex string }

var (
	claudeColumn = regexp.MustCompile(`\|[ \t]*Claude[ \t]*\|`)
	codexColumn  = regexp.MustCompile(`\|[ \t]*Codex[ \t]*\|`)
)

// routingRows reads the markdown tables whose header has both a Claude and a Codex column. In them,
// the agent is the cell that is exactly a backticked name, followed by the Claude and Codex cells.
func routingRows(text string) []route {
	var rows []route
	inTable := false
	for _, line := range lines(text) {
		if !strings.HasPrefix(strings.TrimLeft(line, " \t"), "|") {
			inTable = false
			continue
		}
		if !inTable {
			inTable = claudeColumn.MatchString(line) && codexColumn.MatchString(line)
			continue
		}
		cells := strings.Split(line, "|")
		for i := 1; i+3 < len(cells); i++ {
			if match := agentCell.FindStringSubmatch(strings.TrimSpace(cells[i])); match != nil {
				rows = append(rows, route{match[1], strings.TrimSpace(cells[i+1]), strings.TrimSpace(cells[i+2])})
				break
			}
		}
	}
	return rows
}

// validateRouting checks that the routing table in README.md (when present) lists every agent with
// the model in its frontmatter and the Codex tier generated from it.
func (a *App) validateRouting(p *problems) {
	if !isFile(filepath.Join(a.Root, "global/AGENTS.md")) {
		p.add("global/AGENTS.md: missing")
	}
	const doc = "README.md"
	text, err := os.ReadFile(filepath.Join(a.Root, doc))
	if err != nil {
		return
	}
	rows := routingRows(string(text))
	times := map[string]int{}
	for _, row := range rows {
		times[row.agent]++
		if times[row.agent] == 1 && !isFile(filepath.Join(a.Root, "global/claude/agents", row.agent+".md")) {
			p.add("%s: routing table lists '%s', which has no global/claude/agents/%s.md", doc, row.agent, row.agent)
		}
		if times[row.agent] == 2 {
			p.add("%s: routing table lists '%s' more than once", doc, row.agent)
		}
	}
	for _, file := range a.claudeAgents() {
		name := stem(file)
		front, _ := document(file)
		model := field(front, "model")
		i := slices.IndexFunc(rows, func(row route) bool { return row.agent == name })
		if i < 0 {
			p.add("%s: routing table has no row for agent %s", doc, name)
			continue
		}
		if rows[i].claude != model {
			p.add("%s: routing table says %s runs on '%s' in Claude; its frontmatter says '%s'", doc, name, rows[i].claude, model)
		}
		if rows[i].codex != codexLabel(model) {
			p.add("%s: routing table says %s runs on '%s' in Codex; expected '%s'", doc, name, rows[i].codex, codexLabel(model))
		}
	}
}

func (a *App) validateFiles(p *problems) {
	at := func(file string) string { return filepath.Join(a.Root, file) }
	for _, file := range stackDocs([]string{"laravel", "expo"}) {
		if !isFile(at("project/" + file)) {
			p.add("project/%s: missing seed doc", file)
		}
	}
	const settings = "global/claude/settings.json"
	if isFile(at(settings)) {
		if _, err := jsonx.ReadObject(at(settings)); err != nil {
			p.add("%s: invalid JSON", settings)
		}
	}
	if _, err := a.heldRules(); err != nil {
		p.add("project/held-settings.json: missing or without ask rules")
	}
	want, _ := jsonx.Parse([]byte(`{"commit": "", "pr": "", "sessionUrl": false}`))
	if seed, err := jsonx.ReadObject(at("project/claude/settings.json")); err != nil || !jsonx.Equal(seed.Object("attribution"), want) {
		p.add("project/claude/settings.json: missing or without the empty attribution")
	}
	if info, err := os.Stat(at("project/claude/rules/cloud.md")); err != nil || info.Size() == 0 {
		p.add("project/claude/rules/cloud.md: missing")
	}
	for _, file := range []string{"bin/harness", "global/claude/statusline.sh"} {
		info, err := os.Stat(at(file))
		if err != nil {
			continue
		}
		if exec.Command("bash", "-n", at(file)).Run() != nil {
			p.add("%s: shell syntax error", file)
		}
		if info.Mode()&0o111 == 0 {
			p.add("%s: not executable", file)
		}
	}
}
