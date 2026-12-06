# Feature

**Outcome:** the behavior works for the user on the real surface, built test-first, with no new debt.

1. Trace the part of the system you'll touch and find the existing patterns to copy (`file:line`). Read the one architecture doc in the project's docs map for the layer you're changing (for example `docs/backend/laravel-layers.md` or `docs/frontend/react-structure.md`) for where new code goes.
2. Name the data shape first: the types, models, or state the feature needs (`principles/model-the-domain.md`, `principles/derive-dont-sync.md`). Decide where the module's interface sits (`principles/deep-modules.md`).
3. Check what already solves it: the framework, installed packages, then `catalog.md` (`principles/use-the-ecosystem.md`). Generate scaffolding with the framework's generators.
4. Subtract first: delete what the feature makes dead or duplicate (`principles/subtract-before-add.md`).
5. Pick the seams to test: the public interfaces where behavior is observable (an HTTP endpoint, an Action, a screen). Write them in your todo list; don't stop to confirm them. This overrides the `tdd` skill's rule to confirm seams with the user: in `big-feature` they are confirmed once in the plan, here you choose them.
6. Build in red → green vertical slices, using the `tdd` skill's rules: one failing test at a seam, run it and see it fail for the right reason, write only enough code to pass, run it green, next slice. Each slice crosses every layer it needs: validation and authorization at the boundary (`principles/authorize-at-the-boundary.md`), logic, persistence, and the screen.
7. Screens: follow `playbooks/ui.md` for the screen's states, design-system components, and the look-and-fix loop.
8. Refactor once, with every test green: remove duplication, dead code, and needless layers in what you wrote (in Claude Code, the `simplify` skill does this pass). Tests must pass unchanged.
9. Verify on the surface: run the fast check, then exercise the feature (request, command, or screen).
10. Run `playbooks/production-ready.md` for the layers you touched.

**Stop:** when it works on the surface and the fast check passes. The quality gate re-checks the diff when you stop. Don't commit unless the user asks.

**Reply:** what you built, the packages you added and why, the decisions you made, the evidence, and anything left open.
