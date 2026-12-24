package cli

import (
	"errors"
	"fmt"
	"os"
	"strings"
)

// Run executes one command line and returns its exit status.
func Run(args []string) int {
	a, err := newApp()
	if err != nil {
		fmt.Fprintln(os.Stderr, "error:", err)
		return 1
	}
	err = a.dispatch(args)
	if err == nil {
		return 0
	}
	if !errors.Is(err, errFailed) {
		fmt.Fprintln(os.Stderr, a.paint(red, "error:"), err)
	}
	return 1
}

func (a *App) dispatch(args []string) error {
	command := "help"
	if len(args) > 0 {
		command, args = args[0], args[1:]
	}
	if command == "check" {
		return a.check(args)
	}
	command, err := a.parse(command, args)
	if err != nil {
		return err
	}
	switch command {
	case "install":
		return a.install()
	case "init":
		return a.initProject()
	case "status":
		return a.status()
	case "doctor":
		return a.doctor()
	case "undo":
		return a.undo()
	case "hold":
		return a.runHold()
	case "cloud":
		return a.cloud()
	case "validate":
		return a.validate()
	case "codex-agents":
		return a.codexAgents()
	case "help", "-h", "--help":
		a.help()
		return nil
	}
	return fmt.Errorf("unknown command: %s (see: harness help)", command)
}

// parse reads the options, which can go before or after the arguments. It returns "help" when the
// options ask for it.
func (a *App) parse(command string, args []string) (string, error) {
	asked := command
	for len(args) > 0 {
		arg := args[0]
		args = args[1:]
		stacks, isStack := strings.CutPrefix(arg, "--stack=")
		switch {
		case arg == "-n" || arg == "--dry-run":
			a.dryRun = true
		case arg == "-f" || arg == "--force":
			a.force = true
		case arg == "-y" || arg == "--yes":
			a.assumeYes = true
		case arg == "-h" || arg == "--help":
			command = "help"
		case arg == "--stack":
			if len(args) == 0 {
				return "", fmt.Errorf("--stack needs a value (%s)", joined(knownStacks))
			}
			a.stacks, args = args[0], args[1:]
		case isStack:
			a.stacks = stacks
		case arg == "--no-codely":
			a.noCodely = true
		case arg == "--apply" || arg == "--remove":
			if asked != "hold" {
				return "", fmt.Errorf("%s only goes with hold (see: harness help)", arg)
			}
			a.hold = strings.TrimPrefix(arg, "--")
		case strings.HasPrefix(arg, "-"):
			return "", fmt.Errorf("unknown option: %s (see: harness help)", arg)
		case asked == "cloud" && a.sub == "":
			a.sub = arg
		case (asked == "init" || asked == "cloud") && a.dir == "":
			a.dir = arg
		default:
			return "", fmt.Errorf("unexpected argument: %s (see: harness help)", arg)
		}
	}
	return command, nil
}

func (a *App) help() {
	a.say("%s: the Momotombo agent harness for Claude Code and Codex\n%s", a.paint(bold, "harness"), usage)
}

const usage = `
Global layer (this machine):
  harness install [--dry-run] [--force]   Link agents, skills, and instructions; merge settings
  harness status                          Show what is installed, missing, or broken
  harness doctor                          Check tools, links, and settings
  harness undo [--dry-run] [--yes]        Restore the files replaced by the last install
  harness hold [--apply|--remove]         List the repositories in ~/BN, where the agent must ask before
                                          a commit, push, or PR (--apply, --remove: the local ask rules)

Project layer (a product repository):
  harness init [dir] [--stack laravel,php,react,expo,go,rust,android,ios] [--no-codely] [--dry-run]
                                          Add AGENTS.md, docs/ conventions, the Codely rule
                                          skill, the stack's skills, and the files a cloud
                                          session needs (not in ~/BN). Never overwrites.
  harness cloud check [dir]               Say whether a project works in the cloud (Nube, Mixto, Solo Mac)
                                          and what is missing. A folder of projects prints a table.

Maintenance:
  harness check [--fast] [--list]         ShellCheck, validate, the Go checks, and the Bats suites (--fast:
                                          only the suites that cover changed files; --list: print them)
  harness validate                        Check skills, agents, settings, and scripts (used by CI)
  harness codex-agents                    Regenerate global/codex/agents/*.toml from the Claude agents

Options:
  -n, --dry-run   Show what would change without changing anything
  -f, --force     Replace conflicting files (a backup is saved first)
  -y, --yes       Don't ask for confirmation`
