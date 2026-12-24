# Big feature

Three or more vertical slices, a new data model, a migration on shared data, or a plan with several phases.

**Outcome:** the whole plan built and verified, one reviewable branch per phase, with the plan visible to the user and no stop unless it crosses the approval boundary.

1. Read the affected areas (`analyst` for a wide sweep) and what already solves the problem (`principles/use-the-ecosystem.md`).
2. Post a short plan in the chat, no files, and start building in the same turn:
   - **Data shape and contracts**: models, states, routes and payloads, events, screen props.
   - **Phases**: each a vertical slice that works on its own and can be reviewed in one sitting, with its branch, the skill it needs, and the command or screen that proves it.
   - **Decisions**: choices the request didn't state, packages to install, and what is out of scope.
   - **Security and edges**: who may do what and where it is enforced; empty, error, retry, and large-data cases; the rollback of each migration.

   Ask for approval only for the items past the approval boundary (a migration on shared data, a dependency outside the install criteria) and the design of new screens (`playbooks/ui.md`), once. Build the phases that don't depend on the answer meanwhile.
3. Build every phase in order. For each one:
   - Create its branch on top of the previous one (`git-conventions`, Stacked pull requests).
   - Build it test-first, one failing test at a time (the `tdd` skill), through every layer it needs. Screens follow `playbooks/ui.md`. Then delete what the change made dead.
   - Run the fast check, use the feature on its real surface, commit, and start the next phase in the same turn.
   - Phases on disjoint files may run side by side (`playbooks/parallel.md`).
4. If the code proves the plan wrong, change the plan, say what changed and why, and keep going.
5. Follow `playbooks/integrate.md` once for the whole stack.

**Reply**, in the order of the global closing message:
1. **Terminado**, or **Falta X**. A phase that wasn't verified counts as missing.
2. What only the user can do (accounts, secrets, a merge).
3. One line per phase, with its branch or pull request and its evidence, plus the deviations from the plan.
4. At most three recommendations, the most valuable first.
5. Risks: what could break in production, how you would notice, and how to roll back.
