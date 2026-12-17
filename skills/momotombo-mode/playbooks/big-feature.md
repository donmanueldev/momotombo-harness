# Big feature

For a change of three or more vertical slices, a new data model, a migration on shared data, or a plan with several phases.

**Outcome:** the whole plan built and verified, one reviewable branch per phase, with the plan visible to the user and no stop unless it crosses the approval boundary.

1. Investigate the affected areas (`playbooks/investigate.md`; use `analyst` for a wide sweep).
2. Write a short plan in the chat, no files:
   - **Data shape**: the models, types, and states.
   - **Contracts**: routes and payloads, commands, events, screen props. Public signatures only.
   - **Seams**: the public interfaces the tests will exercise (`tdd` skill). Don't stop to confirm them.
   - **Packages**: what the framework or `catalog.md` already solves, and the packages you will install (`principles/use-the-ecosystem.md`).
   - **Phases**: each a vertical slice that works and is verifiable on its own (`principles/sequence-verifiable-units.md`), small enough to review in one sitting. Name for each one its playbook and stack skill, the command or screen that proves it, and its branch.
   - **Decisions**: choices not stated in the request, and what is out of scope.
   - **Security**: who may do what, and where it is enforced.
   - **States and edges**: loading, empty, error, and success per screen; permissions, retries, large data, slow network; a rollback for migrations.
3. Post the plan and start building in the same turn. Stop for approval only if the plan includes something past the approval boundary (a migration on shared data, a dependency outside the install criteria, anything that leaves the machine and the request didn't ask for); then ask once, for those items only.
4. Build every phase in order with `playbooks/feature.md`. Phases that touch disjoint files may run side by side with `playbooks/parallel.md`. For each phase:
   - Create its branch on top of the previous phase's branch (`git-conventions`, Stacked pull requests).
   - Load the skill the plan names before writing its code.
   - Commit when its checks pass, then start the next phase in the same turn. A finished phase is progress, not a stopping point.
5. After the last phase, run `playbooks/production-ready.md` across the whole feature. If the request covers pull requests, follow `playbooks/integrate.md` once for the whole stack.
6. If the code proves the plan wrong, change the plan, say what changed and why, and keep going.

**Stop:** when every phase is built, verified, and committed, and its pull request is open if the request covers them.

**Reply:** answer "did you finish, and what's next?" without being asked, in this order:
1. **Finished**, or **not finished: what is missing**, as the first line. A phase that wasn't verified counts as missing.
2. What was built, one line per phase with its branch or pull request and its evidence, plus the deviations from the plan.
3. What is missing: what you couldn't verify, and what only the user can do (accounts, secrets, a merge).
4. What you recommend next: at most three improvements, the most valuable first.
5. Risks: what could break in production, how you would notice, and how to roll back. Say so when there are none worth naming.
