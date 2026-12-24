# Kitchen: Go

Verified against the Go, golangci-lint v2, and govulncheck docs (December 2026). Check the installed versions' docs before changing this setup.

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
   Run `golangci-lint config verify`. The `comments` preset turns off the doc-comment rules (`revive` `exported` and `package-comments`), which would demand a doc comment on every export. A published library that needs godoc can drop it.
3. One check command, in a `Makefile` or `Taskfile.yml`:
   - check: `golangci-lint fmt --diff && golangci-lint run && go test -race ./... && go tool govulncheck ./...`
   - fast check: `golangci-lint run --new-from-rev=HEAD && go test ./...` (Go caches results: only the changed packages and the ones that import them run again; `-race` stays in the full check)
4. Name both in the project's `AGENTS.md` (`**Check:**` and `**Fast check:**`).
5. Prove it: add an unchecked `err`, an unused function, and an unformatted file; the check must fail. Revert them.
