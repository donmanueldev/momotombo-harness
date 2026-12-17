# Autonomous run

For "run until done", "I'm going to bed", or a long task with a goal a command can check.

**Outcome:** the goal met, proven by a command, without the user in the loop.

1. Write the goal as a check that fails today and passes only when the work is done: the project's check command, a test file, a script. Run it once and see it fail. A goal no command can check doesn't qualify; do it with the matching playbook instead.
2. Pick a round limit that fits the work (each round is one attempt to stop), at most 50.
3. Start the loop, one of the two, never both:
   - Claude Code: the native `/goal <condition>`, with the check command in the condition. It only works as a message of its own: inside a sentence it is plain text and sets nothing. Set it yourself if the session has a tool for it; otherwise give the user the exact line to send, and start working without waiting for it.
   - Codex, or when `/goal` isn't available: `harness loop start --max <N> --done "<check command>" "<goal in one sentence>"` from the repository.
4. Work with the matching playbook. Each time you stop, the loop checks the goal: when it isn't met, you get the reason back and keep going. Read the output; don't repeat a failed approach (`principles/attack-the-premise.md`). Never edit the check, its tests, or its config to make it pass (`principles/never-lower-the-bar.md`).
5. The approval boundary still holds: no push, merge, deploy, or shared data without approval. If the goal needs one, end the loop (`harness loop stop`, or ask the user for `/goal clear`) and report.

**Stop:** when the check passes, the round limit is reached, or the check fails with the same output 3 rounds in a row.

**Reply:** the five parts of `playbooks/big-feature.md`, with the passing check output as evidence. If the limit was reached, where it stands and why.
