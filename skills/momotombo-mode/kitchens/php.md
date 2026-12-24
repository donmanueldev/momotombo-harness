# Kitchen: PHP (without Laravel)

For PHP projects that don't use Laravel. A Laravel app uses `kitchens/laravel.md`. Verified against the PHPStan, Rector, Pest, and Pint docs (December 2026).

## Setup

1. Install: `composer require --dev laravel/pint phpstan/phpstan shipmonk/dead-code-detector rector/rector pestphp/pest`, then `vendor/bin/pest --init`.
2. `pint.json`: `{ "preset": "per" }`. `phpstan.neon.dist`: `level: 8`, `paths: [src, tests]`, and include `vendor/shipmonk/dead-code-detector/rules.neon`. `rector.php`: `RectorConfig::configure()->withPaths([__DIR__.'/src', __DIR__.'/tests'])->withPhpSets()->withPreparedSets(deadCode: true, codeQuality: true, typeDeclarations: true, earlyReturn: true)`.
3. `tests/ArchTest.php`: `arch()->preset()->php();` and `arch()->preset()->security();`, plus the project's layer rules (`docs/backend/laravel-layers.md` shows the pattern).
4. Scripts in `composer.json`:
   ```json
   "check": ["pint --test", "phpstan analyse", "rector --dry-run", "pest --parallel", "@composer audit"],
   "check:fast": ["pint --dirty --test", "phpstan analyse", "pest --parallel --tia"]
   ```
   What `--tia` needs, and what to use on Pest 4: `kitchens/laravel.md`, Setup step 5.
5. Name both in the project's `AGENTS.md`.
6. Prove it: a method without a return type, an unused private method, and a `var_dump()`; `composer check` must fail. Revert them.

In a library, the dead code detector reports every public method nothing in the repo calls. Mark the intended public API with `@api` in its docblock so only real dead code fails (check the detector's README for how your version turns on its `@api` usage provider).
