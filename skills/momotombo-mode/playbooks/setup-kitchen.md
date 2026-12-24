# Setup kitchen

The kitchen is what rejects bad code before a person sees it: linter, formatter, type checker, test runner, and one check command.

**Outcome:** the project has a fast check and a full check that catch the mistake at hand, and both pass.

1. If the stack has a kitchen guide, follow it: `kitchens/laravel.md`, `kitchens/php.md`, `kitchens/react.md`, `kitchens/expo.md`, `kitchens/go.md`, `kitchens/rust.md`, `kitchens/android.md`, `kitchens/ios.md`. Otherwise find what the ecosystem offers (official docs first): its linter, formatter, type checker, and test runner. Reuse what the project has before adding anything.
2. Wire two commands and name both in the project's `AGENTS.md`:
   - `check`: everything, whole suite included. It runs once, before the PR.
   - `check:fast`: only the analysis and tests related to what changed, through the tool's own option (`--dirty`, `--changed`, `--onlyChanged`, a result cache). It runs many times a day, so it never runs the whole suite. If a project's `check:fast` still does, replace it with the one in its kitchen.
3. For a correction the user made twice, encode it (`principles/quality.md`): enable the lint rule that catches it, add a test or a type, or write a small script. Only when none can, record it in text: Boost's `record-rule` in a Laravel project with Boost, otherwise a `docs/` page with `create-rule` (`codely-doc-create` in projects set up earlier).
4. Install what the kitchen needs under `principles/use-the-ecosystem.md`, through the lockfile.
5. Run the full check. Fix what it finds, or, for a large legacy backlog, ask the user before setting a baseline the tool supports, so new code is held to the rule (`principles/quality.md`).

**Stop:** when both checks run green and the new rule fails on an example of the mistake.

**Reply:** what was added, the commands, and the proof that the rule catches the mistake.
