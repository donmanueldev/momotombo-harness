# Autonomous run

For "run until done", "I'm going to bed", or a long task whose goal a command can check.

**Outcome:** the goal met, proven by a command, without the user in the loop.

1. Pick the command that fails today and passes only when the work is done (the tests of the feature, a script, the full check only when the goal is the whole project), and run it once to see it fail. If no command can check the goal, do the task the usual way.
2. Write a `/goal` with that command and a limit:

   ```
   /goal `php artisan test --filter=Checkout` exits 0 and its output is shown in the last message, with no test skipped, deleted, or loosened, or stop after 20 turns
   ```

   A small model judges the condition after every turn and only reads the conversation, so name an output it can see, and always print it. The limit is part of the condition. `/goal` only works as a message of its own: set it yourself if the session has a tool for it; otherwise give the user the exact line and start working. Headless: `claude -p "/goal …"`.
3. Work as usual, with the matching playbook if there is one. Between turns, run only the goal's command: no reviewers and no `production-ready` until the end.
4. After two failed attempts on one idea, question the idea. Never edit the check to make it pass (`principles/quality.md`).
5. The approval boundary still holds. If the goal needs a merge, a deploy, or shared data that wasn't approved, or the design of a new screen that the user hasn't seen, do the rest and report it.
6. When the goal is met, follow `playbooks/integrate.md` once.

**Reply:** the parts of `playbooks/big-feature.md`, with the passing output as evidence, or where it stands if the limit was reached.
