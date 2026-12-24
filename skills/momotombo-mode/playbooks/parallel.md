# Parallel

Independent tasks on disjoint files: several bugs, a feature's separate slices, a sweep across modules.

**Outcome:** every task done and verified, without two agents ever touching the same file.

**Lead mode** is for audits, bug hunts, release prep, or large refactors that need the whole codebase read first. Suggest it in one line and wait for approval. In lead mode this session audits (every problem with `file:line` or output, each bug reproduced), shows the plan and the number of workers, waits for approval, and writes code only to fix a small defect in returned work.

1. Split the work into tasks whose files don't overlap. Tasks that share a file, a migration, or a schema run one after another.
2. Write one brief per task: the goal, the files it may touch, the acceptance criteria, the checks to run, and what to return.
3. Run them. Claude Code: one `worker` per task with `isolation: "worktree"`, in the background, all in one message. Codex: one session per task in its own worktree (`git worktree add ../<repo>-<task> -b <task-branch>`).
4. Review every diff yourself; a report isn't evidence. Fix a small defect, and send larger ones back to the same worker with what's wrong.
5. Workers leave their work uncommitted. Apply each accepted diff, new files included, to the current branch one at a time, with the fast check after each, then remove the worktrees.

**Reply:** one line per task with its result and evidence, what is left, and what you recommend next.
