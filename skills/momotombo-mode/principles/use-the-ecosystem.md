# Use the ecosystem

**When:** about to write a helper, validator, parser, regex, formatter, or UI primitive, or adding, upgrading, or removing a package.

- Hand-rolling a solved problem is a defect. Dates, time zones, business hours, money, phone numbers, emails, slugs, CSV, PDF, permissions, state machines, schemas, and UI controls are solved. Look in this order: the language or framework, a package the project already has, then a well-known package (`catalog.md`, the section for your stack). Read the package's current docs before using it.
- Generate, don't type: `php artisan make:*`, `npx shadcn@latest add <component>`, `npx expo install <package>`, the framework's starters. Never write by hand what a generator produces, then delete the generator's boilerplate comments.
- Add a project dependency without asking when it meets every criterion:
  - a release in the last 12 months;
  - wide use: the ecosystem's standard choice (in `catalog.md`, recommended by the framework's docs, or published by the framework's own organization), or at least 100k weekly npm downloads, 1M total Packagist installs, or 1k dependents on crates.io, pkg.go.dev, or Maven Central;
  - license MIT, Apache-2.0, BSD, or ISC;
  - no new advisory: run the ecosystem's audit before and after (`composer audit`, `npm audit`, `govulncheck`, `cargo deny check advisories`) and the package adds none. Existing advisories don't block it; report them.
  Install through the lockfile (`composer require`, `npm install`, `npx expo install`, `go get`, `cargo add`, Gradle version catalog, Swift Package Manager) and name each new package and why in your reply.
- Ask first for: a framework major upgrade, a copyleft or paid license, replacing a package the project already uses, a tool installed on the machine rather than in the project (`brew`, `cargo install`, global binaries; prefer a project-local dev dependency or `go tool`), and, in an Expo app that ships over-the-air updates, a package with native code (it needs a new store build).
- Remove packages your change made unused.

**Bad:** a regex to validate phone numbers, or a loop over hours to check if a shop is open. **Good:** `propaganistas/laravel-phone`'s `phone` rule, and `spatie/opening-hours`' `isOpenAt()`.
