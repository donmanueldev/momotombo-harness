# Autonomous run

For "run until done", "I'm going to bed", or a long task whose goal a command can check.

**Outcome:** the goal met, proven by a command, without the user in the loop.

1. Pick the command that fails today and passes only when the work is done (the tests of the feature, a script, the full check only when the goal is the whole project), and run it once to see it fail. If no command can check the goal, do the task with its playbook instead.
2. Write a `/goal` with that command and a limit:

   ```
   /goal `php artisan test --filter=Checkout` exits 0 and its output is shown in the last message, with no test skipped, deleted, or loosened, or stop after 20 turns
   ```

   A small model judges the condition after every turn and only reads the conversation, so name an output it can see, and always print it. The limit is part of the condition. `/goal` only works as a message of its own: set it yourself if the session has a tool for it; otherwise give the user the exact line and start working. Headless: `claude -p "/goal …"`.
3. Work with the matching playbook. Between turns, run only the goal's command: no reviewers and no `production-ready` until the end. In strict mode the quality gate already runs the fast check on every stop, so leave it out of the goal and don't run it again.
4. After two failed attempts on one idea, question the idea (`principles/attack-the-premise.md`). Never edit the check to make it pass (`principles/never-lower-the-bar.md`).
5. The approval boundary still holds. If the goal needs a push, a merge, or shared data that wasn't approved, stop and report.
6. When the goal is met, review once with `playbooks/integrate.md` if the user asked for a PR.

`harness loop start --max <N> --done "<command>" "<goal>"` is the fallback where `/goal` doesn't exist: a hook runs the command on every stop. Never use both.

**Reply:** the parts of `playbooks/big-feature.md`, with the passing output as evidence, or where it stands if the limit was reached.
