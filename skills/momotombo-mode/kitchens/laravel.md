# Kitchen: Laravel

Verified against the Laravel 13, Larastan, Rector, rector-laravel, and Pest docs (November 2026). Check the installed versions' docs before changing this setup.

## Tools

| Tool | Catches | Package |
|---|---|---|
| Pint | formatting | `laravel/pint` (ships with Laravel) |
| Larastan | type errors, wrong Eloquent usage, dead branches | `larastan/larastan` |
| Rector + rector-laravel | legacy and deprecated patterns, dead code, missing types | `rector/rector`, `driftingly/rector-laravel` |
| Pest | behavior | `pestphp/pest` (ships with the starter kits; Pest 5 needs PHP 8.4+, so on PHP 8.3 stay on Pest 4) |
| Pest architecture tests | layer violations, `dd`/`dump` left in code, insecure functions | built into Pest (`arch()`) |
| ShipMonk dead code detector | unused classes, methods, and constants, including Laravel entry points | `shipmonk/dead-code-detector` |
| jscpd | copy-pasted blocks in PHP and TypeScript | `jscpd` (npm) |
| Pest browser tests | the user flow in a real browser, JS errors, accessibility smoke | `pestphp/pest-plugin-browser` + Playwright |
| `Model::shouldBeStrict()` | N+1 lazy loading, silently discarded attributes, missing attributes | Laravel (no package) |

`harness init` adds `phpstan.neon.dist` (level 8) and `rector.php` (PHP and Laravel version sets from `composer.json`, dead code, code quality (including early return), type declarations, Laravel code quality and collections) when they are missing.

## Setup

1. Laravel Boost first: if `boost.json` is missing, `composer require laravel/boost --dev` and `php artisan boost:install` (guidelines, skills, MCP for Claude Code and Codex). On an existing app, run the `infer-conventions` skill to record its conventions as `.ai/rules`. Boost owns how to write Laravel; this kitchen only adds what rejects bad code.
2. Install (`principles/use-the-ecosystem.md`): `composer require --dev larastan/larastan rector/rector driftingly/rector-laravel shipmonk/dead-code-detector` and `npm install -D jscpd`. Without `phpstan/extension-installer`, add `vendor/shipmonk/dead-code-detector/rules.neon` to the `includes` of `phpstan.neon.dist`.
3. Architecture tests: copy the Pest `arch()` rules from `docs/backend/laravel-layers.md` into `tests/Unit/ArchTest.php` (a `*Test.php` file inside a suite folder `phpunit.xml` scans; presets `php`, `security`, `laravel`, plus the layer rules).
4. Duplication: a `.jscpd.json` with `{ "path": ["app", "resources/js"], "ignore": ["**/components/ui/**", "**/actions/**", "**/routes/**"], "minTokens": 70, "threshold": 1, "gitignore": true, "exitCode": 1, "reporters": ["console"] }`.
   Strict models: in `AppServiceProvider::boot()`, `Model::shouldBeStrict(! $this->app->isProduction());`. Browser tests: `composer require --dev pestphp/pest-plugin-browser`, `npm install -D playwright`, `npx playwright install chromium`; one browser test per main user flow in `tests/Browser/`, using `visit()` and `assertNoJavaScriptErrors()`.
5. Add the scripts to `composer.json`:
   ```json
   "check": ["pint --test", "phpstan analyse --memory-limit=1G", "rector --dry-run", "npx jscpd", "pest --parallel", "@composer audit"],
   "check:fast": ["pint --dirty --test", "phpstan analyse --memory-limit=1G", "pest --parallel --tia"]
   ```
   In the fast check, PHPStan's result cache re-analyses only what changed, and Pest 5's `--tia` runs only the tests your changes affect and replays the rest. TIA needs pcov or Xdebug and a default branch it can resolve (`git remote set-head origin -a`, or `pest()->tia()->defaultBranch('main')`); without a coverage driver it runs the whole suite. On Pest 4 there is no `--tia`: use `pest --dirty`, which runs only the test files you changed, and run by hand the tests that cover the source you changed. jscpd here covers `app` and `resources/js`, so leave it out of `package.json`. The React side (`resources/js`) follows `kitchens/react.md`; add `npm audit --omit=dev` to `check` there.
6. Existing code: run `vendor/bin/rector` once and review the diff as its own commit. Then, with the user's approval, run `vendor/bin/phpstan analyse --generate-baseline` and add `phpstan-baseline.neon` to the `includes` of `phpstan.neon.dist`, so new code meets level 8 while the backlog shrinks.
7. Name both commands in the project's `AGENTS.md` (`**Check:**` and `**Fast check:**`).
8. Prove it: write a method with a missing return type and a `compact()` call in a controller, an unused public method, a duplicated 15-line block, and an Action that type-hints `Request`; `composer check` must fail on each. Revert them.

## NativePHP

A NativePHP app (desktop or mobile) is still a Laravel app: this kitchen applies. NativePHP's own guidelines and skill (through Boost) own its APIs. Verify a mobile build on a local simulator or emulator with argent (`argent-ui-testing`), and save the main flow with `argent-create-e2e`.

## What this enforces, and what stays with you

- Rector rewrites deprecated framework calls and legacy patterns, so the agent stops copying them.
- Larastan rejects untyped and wrongly typed code at level 8.
- Pest architecture tests keep each layer in its place; the dead code detector and jscpd fail the check on unused code and copy-paste.
- Still on you, per `principles/authorize-at-the-boundary.md`: a Form Request for every input and a Policy for every protected action.
