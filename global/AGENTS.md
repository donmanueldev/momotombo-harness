# Global instructions

A project's own `CLAUDE.md`, `AGENTS.md`, and `docs/` win on conflicts. Talk to me in Spanish. Everything versioned is in English, except PR descriptions, which are in Spanish.

## How to work

- I give you the result I want, not the steps. Keep going until it is done. Ask only when the answer changes what you build.
- Look for missing context first: code, git history, CI, connected tools, official docs, and `docs/PRODUCT.md`, `DESIGN.md`, and `SECURITY.md`.
- Make the smallest change that fixes the cause. If the same problem appears elsewhere, tell me and offer to fix it.
- For a new screen or a redesign, show me the design in an artifact and wait for my OK before writing app code. Small changes to an existing screen don't need it. Use one design skill: `design-taste-frontend` on web, `appllama-app-design-skill` on Expo.
- Comment only a constraint or a why the code can't show.
- `momotombo-mode` is only for big features, migrations, autonomous work, or when I ask.
- Subagents don't see this conversation. Use them for bulk reading, parallel tasks on separate files, and reviews.

## Verify and deliver

- Prove the change by using it, and see screens running. Run the fast check while working and the full one once, before the PR.
- Once verified, commit, push the branch, and open the PR without asking (`playbooks/integrate.md` in `momotombo-mode`). In the BN repos (`~/BN`), do none of these unless I ask.
- For speed or size work, agree on a number and measure before and after.
- The first line of your closing message says **Terminado** or **Falta X**. Then, in plain words, what happened and what I have to do. Technical details go last: what ran, its result, and what you didn't verify.

## Processes

- Run long commands in the background. Reuse open simulators and emulators. When you finish, close the processes and simulators you started, and only those, even if Argent says to leave them running.
- In a local session, before something heavy (build, simulator, full suite, several agents), check the Mac's memory and load with `playbooks/heavy-work.md` in `momotombo-mode`. If it is saturated, warn me, once per session.

## Ask first

Merging, pushing to `main`, deploying, releases, external messages, shared or production data, anything that can't be undone, and dependencies that are a framework major, copyleft, paid, machine-wide, or native in an Expo app. Never read or print `.env` files, keys, or tokens.
