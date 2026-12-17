# Feature

**Outcome:** the behavior works for the user on the real surface, built test-first, with no new debt.

**Before building**, settle these in whatever order the work calls for:
- Where it goes: the existing patterns to copy (`file:line`), and the one architecture doc in the project's docs map for the layer you're changing (for example `docs/backend/laravel-layers.md` or `docs/frontend/react-structure.md`).
- The data shape: the types, models, or state the feature needs (`principles/model-the-domain.md`, `principles/derive-dont-sync.md`), and where the module's interface sits (`principles/deep-modules.md`).
- What already solves it: the framework, installed packages, then `catalog.md` (`principles/use-the-ecosystem.md`). Scaffolding comes from the framework's generators.
- What the feature makes dead or duplicate, deleted first (`principles/subtract-before-add.md`).
- The seams to test: the public interfaces where behavior is observable (an HTTP endpoint, an Action, a screen). You choose them without stopping to confirm; this overrides the `tdd` skill's rule to confirm seams with the user (in `big-feature` they go in the posted plan).

**Build** in this order, because each test must fail before its code exists:

1. Red → green vertical slices, using the `tdd` skill's rules: one failing test at a seam, run it and see it fail for the right reason, write only enough code to pass, run it green, next slice. Each slice crosses every layer it needs: validation and authorization at the boundary (`principles/authorize-at-the-boundary.md`), logic, persistence, and the screen, which follows `playbooks/ui.md`.
2. Refactor once, with every test green: remove duplication, dead code, and needless layers in what you wrote in this session. Tests pass unchanged.
3. Verify on the surface: run the fast check, then exercise the feature (request, command, or screen).
4. Run `playbooks/production-ready.md` for the layers you touched.

**Stop:** when it works on the surface and the fast check passes. The quality gate re-checks the diff when you stop. Don't commit unless the user asks, or this is a phase of `playbooks/big-feature.md`, which commits each one.

**Reply:** what you built, the packages you added and why, the decisions you made, the evidence, and anything left open.
