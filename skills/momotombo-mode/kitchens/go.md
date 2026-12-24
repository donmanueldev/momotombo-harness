# Kitchen: Go

Verified against the Go, golangci-lint v2, and govulncheck docs (December 2026). Check the installed versions' docs before changing this setup.

## Tools

| Tool | Catches |
|---|---|
| golangci-lint v2 (`standard` linters: `errcheck`, `govet`, `staticcheck`, `unused`, `ineffassign`) | unchecked errors, suspicious code, dead code, simplifications |
| golangci-lint formatters: `gofumpt`, `goimports` | formatting and import order |
| `go test -race` | behavior and data races |
| `govulncheck` | known vulnerabilities in the code paths you actually call |

## Setup

1. Install golangci-lint v2 as a binary after asking the user (a machine tool; its docs advise against `go install`), and govulncheck as a module tool: `go get -tool golang.org/x/vuln/cmd/govulncheck`.
2. `.golangci.yml`:
   ```yaml
   version: "2"
   linters:
     default: standard
     enable:
       - bodyclose
       - errorlint
       - gosec
       - nilerr
       - revive
       - sqlclosecheck
     exclusions:
       presets:
         - comments
         - std-error-handling
   formatters:
     enable:
       - gofumpt
       - goimports
   ```
   Run `golangci-lint config verify`. The `comments` preset turns off the doc-comment rules (`revive` `exported` and `package-comments`), which would demand a doc comment on every export: the restated docs `principles/code-says-what.md` rules out. A published library that needs godoc can drop it.
3. One check command, in a `Makefile` or `Taskfile.yml`:
   - check: `golangci-lint fmt --diff && golangci-lint run && go test -race ./... && go tool govulncheck ./...`
   - fast check: `golangci-lint run --new-from-rev=HEAD && go test ./...` (Go caches results: only the changed packages and the ones that import them run again; `-race` stays in the full check)
4. Name both in the project's `AGENTS.md` (`**Check:**` and `**Fast check:**`).
5. Prove it: add an unchecked `err`, an unused function, and an unformatted file; the check must fail. Revert them.

## What this enforces, and what stays with you

- Errors are checked and wrapped (`errorlint`); dead code and unused results fail the lint.
- Still on you: `context.Context` as the first parameter of anything that does I/O, timeouts on every outbound HTTP client, table-driven tests through exported functions, and interfaces declared where they are consumed, not where they are implemented (`principles/deep-modules.md`).
