package cli

import (
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
)

// document splits a markdown file into its YAML frontmatter lines and its body.
func document(path string) (front []string, body string) {
	data, _ := os.ReadFile(path)
	all := lines(string(data))
	if len(all) > 0 && all[0] == "---" {
		if end := slices.Index(all[1:], "---"); end >= 0 {
			front, all = all[1:end+1], all[end+2:]
		} else {
			front, all = all[1:], nil
		}
	}
	for len(all) > 0 && all[0] == "" {
		all = all[1:]
	}
	if len(all) == 0 {
		return front, ""
	}
	return front, strings.Join(all, "\n") + "\n"
}

// field returns the value of a top-level frontmatter key, or "".
func field(front []string, key string) string {
	for _, line := range front {
		if value, ok := strings.CutPrefix(line, key+": "); ok {
			return value
		}
	}
	return ""
}

// preloadedSkills reads the "skills:" list of an agent.
func preloadedSkills(front []string) []string {
	var skills []string
	start := slices.IndexFunc(front, func(line string) bool { return strings.HasPrefix(line, "skills:") })
	if start < 0 {
		return nil
	}
	for _, line := range front[start+1:] {
		item, ok := strings.CutPrefix(line, "  - ")
		if !ok {
			break
		}
		if words := strings.Fields(item); len(words) > 0 {
			skills = append(skills, words[0])
		}
	}
	return skills
}

// codexTier maps Claude's model tier to Codex. Only the haiku tier pins a model (the cheap one);
// the others inherit the session's model ("").
func codexTier(model string) (codexModel, effort string) {
	switch model {
	case "haiku":
		return "gpt-6-luna", "low"
	case "sonnet":
		return "", "medium"
	}
	return "", "high"
}

// codexLabel is the Codex column of the routing table, e.g. "gpt-6-luna, low".
func codexLabel(model string) string {
	codexModel, effort := codexTier(model)
	if codexModel == "" {
		codexModel = "session model"
	}
	return codexModel + ", " + effort
}

func tomlString(s string) string {
	return `"` + strings.NewReplacer(`\`, `\\`, `"`, `\"`).Replace(s) + `"`
}

var writingTool = regexp.MustCompile(`Bash|Edit|Write`)

const generatedMark = "# Generated from global/claude/agents/"

// codexAgent renders the Codex twin of a Claude agent.
func (a *App) codexAgent(path string) string {
	front, body := document(path)
	name, tools := field(front, "name"), field(front, "tools")
	codexModel, effort := codexTier(field(front, "model"))
	var b strings.Builder
	add := func(parts ...string) { b.WriteString(strings.Join(parts, "") + "\n") }
	add(generatedMark, name, ".md by 'harness codex-agents'. Edit that file, then regenerate.")
	add("name = ", tomlString(name))
	add("description = ", tomlString(field(front, "description")))
	if codexModel != "" {
		add(`model = "`, codexModel, `"`)
	}
	add(`model_reasoning_effort = "`, effort, `"`)
	// Codex has no tool list per agent, so the sandbox enforces what `tools` does in Claude.
	if tools != "" && !writingTool.MatchString(tools) {
		add(`sandbox_mode = "read-only"`)
	}
	add("developer_instructions = '''")
	b.WriteString(body)
	for _, skill := range preloadedSkills(front) {
		add("\nPreloaded skill `", skill, "` (its files are in ~/.agents/skills/", skill, "/):\n")
		_, body := document(filepath.Join(a.Root, "skills", skill, "SKILL.md"))
		b.WriteString(body)
	}
	add("'''")
	return b.String()
}

func (a *App) claudeAgents() []string {
	return filesWithSuffix(filepath.Join(a.Root, "global/claude/agents"), ".md")
}

func (a *App) codexAgentFile(name string) string {
	return filepath.Join(a.Root, "global/codex/agents", name+".toml")
}

func (a *App) codexAgentFiles() []string {
	return filesWithSuffix(filepath.Join(a.Root, "global/codex/agents"), ".toml")
}

func (a *App) codexAgents() error {
	rel := func(path string) string { return strings.TrimPrefix(path, a.Root+"/") }
	for _, file := range a.claudeAgents() {
		out := a.codexAgentFile(stem(file))
		if err := writeFile(out, a.codexAgent(file)); err != nil {
			return err
		}
		a.ok("%s", rel(out))
	}
	for _, out := range a.codexAgentFiles() {
		data, _ := os.ReadFile(out)
		if isFile(filepath.Join(a.Root, "global/claude/agents", stem(out)+".md")) || !strings.HasPrefix(string(data), generatedMark) {
			continue
		}
		if err := os.Remove(out); err != nil {
			return err
		}
		a.ok("removed %s (its Claude agent is gone)", rel(out))
	}
	return nil
}
