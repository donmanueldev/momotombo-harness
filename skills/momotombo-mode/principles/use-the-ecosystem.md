# Use the ecosystem

**When:** about to write a helper, validator, parser, regex, or UI control, or adding, upgrading, or removing a package.

- Don't hand-roll a solved problem (dates, time zones, business hours, money, phone numbers, CSV, PDF, permissions, state machines, UI controls). Look in this order: the framework, a package the project has, then a well-known one (`catalog.md`, the section for your stack).
- Generate, don't type: `php artisan make:*`, `npx shadcn@latest add <component>`, `npx expo install <package>`.
- Install a project dependency without asking when it meets every criterion, through the lockfile, and name it and why in your reply:
  - a release in the last 12 months;
  - the ecosystem's standard choice (in `catalog.md`, or recommended by the framework's docs), or at least 100k weekly npm downloads, 1M Packagist installs, or 1k dependents elsewhere;
  - license MIT, Apache-2.0, BSD, or ISC;
  - no new advisory in the ecosystem's audit, run before and after.
- Ask first for: a framework major upgrade, a copyleft or paid license, replacing a package the project uses, a tool installed on the machine (`brew`, `cargo install`), and, in an Expo app that ships over-the-air updates, a package with native code (it needs a new store build).
- Remove packages your change made unused.

**Bad:** a regex for phone numbers, or a loop over hours to check if a shop is open. **Good:** `propaganistas/laravel-phone`'s `phone` rule, and `spatie/opening-hours`' `isOpenAt()`.
