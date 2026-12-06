# Big feature

For a change of three or more vertical slices, a new data model, or a migration on shared data.

**Outcome:** the whole feature built and verified, with the plan visible to the user and no stop unless it crosses the approval boundary.

1. Investigate the affected areas (`playbooks/investigate.md`; use `analyst` for a wide sweep).
2. Write a short plan in the chat, no files:
   - **Data shape**: the models, types, and states.
   - **Contracts**: routes and payloads, commands, events, screen props. Public signatures only.
   - **Seams**: the public interfaces the tests will exercise (`tdd` skill). Don't stop to confirm them.
   - **Packages**: what the framework or `catalog.md` already solves, and the packages you will install (`principles/use-the-ecosystem.md`).
   - **Phases**: each a vertical slice that works and is verifiable on its own (`principles/sequence-verifiable-units.md`).
   - **Decisions**: choices not stated in the request, and what is out of scope.
   - **Security**: who may do what, and where it is enforced.
   - **States and edges**: loading, empty, error, and success per screen; permissions, retries, large data, slow network; a rollback for migrations.
3. Post the plan and start building in the same turn. Stop for approval only if the plan includes something past the approval boundary (a migration on shared data, a dependency outside the install criteria, anything that leaves the machine); then ask once, for those items only.
4. Build every phase in order with `playbooks/feature.md`. Each phase ends with its checks passing. Phases that touch disjoint files may run side by side with `playbooks/parallel.md`.
   After the last phase, run `playbooks/production-ready.md` across the whole feature.
5. If the code proves the plan wrong, change the plan, say what changed and why, and keep going.

**Stop:** when every phase is built and verified.

**Reply:** what was built per phase, the deviations from the plan, the evidence, and what is left open.
