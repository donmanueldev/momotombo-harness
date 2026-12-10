# Code says what

**When:** writing any code.

- Names carry the what. If code needs a comment to explain what it does, rename, extract, or restructure it until it doesn't.
- A comment states what the code can't: a non-obvious constraint or the reason behind it, in one or two short, factual lines. This is the one rule; the hooks, `comment-sicko`, and `reviewer` apply it. Comments that pass it, for example:
  - an ordering, concurrency, performance, or security constraint the code depends on, with the reason;
  - behavior forced by something we can't change (a platform, vendor, protocol, or library bug);
  - a business or legal rule that comes from outside the code, with its source;
  - a link to the issue or RFC behind a constraint;
  - a license or legal header, a doc comment that defines a published API contract, or an annotation a tool reads (PHPDoc generics, `/// <reference>`, `//go:build`);
  - a tool directive: a formatter directive (`prettier-ignore`), or a one-line suppression of a style rule with its reason on the line. Suppressing a correctness, type, or safety rule (`@ts-ignore`, `@phpstan-ignore`, `# noqa` on a bug finding) needs the user's approval (`never-lower-the-bar.md`).
- When a test, a type, or a lint rule can enforce a constraint cheaply, prefer it to the comment.
- Narration, section banners, restated types or docblocks, commented-out code, and "TODO later" don't stay, and a comment never stands in for a fix. Tests follow the same rule: the test name says what it checks.

**Bad:** `// loop over users and send email`. **Good:** `notifyUnverifiedUsers(users)`, and above the batching, `// The SMS gateway rejects more than 100 recipients per request.`
