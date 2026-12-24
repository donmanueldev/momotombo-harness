# Quality

What stays true whatever the task.

- **Never lower the bar.** When a check fails, fix the code. Without the user's approval, don't add a suppression (`@ts-ignore`, `eslint-disable`, `@phpstan-ignore`, a baseline entry), skip or delete a test, loosen an assertion, or lower a level or threshold. The one exception is a one-line suppression of a style rule with its reason on the line.
- **Fix the cause.** A null check, a retry, or a default value is a fix only when the state it handles is legitimate. When two fixes built on the same assumption failed, stop and test the assumption before a third.
- **Test what the user of the code observes**: the response, the stored record, the event sent. Not that a mock was called. Write the test first, at a public interface you choose without asking (this overrides the `tdd` skill, which asks).
- **Prove it where it lives**: call the endpoint and read the stored data; drive a web screen with `agent-browser` (Pest browser tests for flows worth keeping); drive a mobile screen with argent on a local simulator, never a billed cloud one.
- **A mistake corrected twice becomes a check**: a lint rule, a type, or a test that fails on an example of it. Text is the last resort (Boost's `record-rule`, or a `docs/` page with `create-rule`, or `codely-doc-create` in projects set up earlier).
