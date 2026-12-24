# Integrate

Only when the user asks for a PR or a merge. A plain commit needs the fast check and the `git-conventions` skill, nothing else.

**Outcome:** reviewed, verified work proposed or merged.

1. Commit the pending work with the `git-conventions` skill, so the review sees all of it.
2. Run the project's full check in the background. It must pass. Skip it if it already passed on this same tree.
3. If the change is a feature or touches auth, data, or infrastructure, run `playbooks/production-ready.md` once, only for the layers it touched, and commit what it fixes.
4. Review by size, against the base branch:
   - Docs, config, or under about 30 changed lines of code: read the diff yourself.
   - Anything larger: write the diff to a file outside the repository (`git diff <base>...HEAD > "${TMPDIR:-/tmp}/review.diff"`) and give `reviewer` that path and the original request, in one pass. `security-reviewer` gets the same file only when auth, payments, personal data, uploads, or integrations changed.
5. Check each finding against the code, then fix and commit the **Blocking** ones that hold. Run `reviewer` a second time only if there was one, on a new diff file. Never a third. List the rest for the user.
6. Open the PR with the `git-conventions` skill. Merge only with the user's approval.

**Stop:** when the PR exists and the checks are green.

**Reply:** the PR link, the check results, what the review found and you fixed, and what is left for the user.
