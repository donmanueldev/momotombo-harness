# Integrate

Run only when the user asks to commit, open a PR, or merge.

**Outcome:** reviewed, verified work committed or proposed, with no comments or debt added.

1. Run the project's full check command in the background. It must pass. If `playbooks/production-ready.md` hasn't run on this work, run it now.
2. Size the review by the diff against the base branch:
   - Small (docs, config, or under about 30 changed lines of code): no review agents. Read the diff yourself once, then commit.
   - Otherwise, in parallel: `reviewer`, always; `security-reviewer`, only if auth, payments, personal data, uploads, or integrations changed and production-ready didn't already run it on this diff.
   - The `no-comments` skill only if the quality gate didn't run in this session or the diff includes files written outside it. The gate already blocks added comments.
3. Fix the **Blocking** findings and the accepted comment deletions yourself. List the rest for the user; don't loop. Re-run a reviewer at most once, only if a blocking fix changed logic.
4. Spawn `git-ops` by name for the commits (small, ordered Conventional Commits) and, when asked, the PR. `/commit` and `/open-pr` are the user's shortcuts to the same agent; you can't invoke them. Push and merge only with the user's approval.

**Stop:** when the commits or PR exist and the checks are green.

**Reply:** the commits or PR link, the check results, what the reviews found and what you fixed, and what is left for the user.
