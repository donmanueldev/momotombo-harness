# Code says what

**When:** writing any code.

- Names carry the what. If code needs a comment to explain what it does, rename, extract, or restructure it until it doesn't.
- A comment is allowed only for a why the code cannot show. This is the one list of exceptions; the hooks, `comment-sicko`, and `reviewer` apply it:
  - a license or legal header;
  - behavior forced by something we can't change (a platform, vendor, protocol, or library bug), with the reason;
  - a business or legal rule that comes from outside the code, with its source;
  - a doc comment that defines a published API contract, or an annotation a tool reads (PHPDoc generics, `/// <reference>`, `//go:build`);
  - a link to the issue or RFC behind a constraint;
  - a tool directive: a formatter directive (`prettier-ignore`), or a one-line suppression of a style rule with its reason on the line. Suppressing a correctness, type, or safety rule (`@ts-ignore`, `@phpstan-ignore`, `# noqa` on a bug finding) is never allowed without the user's approval (`never-lower-the-bar.md`).
- No narration, section banners, restated JSDoc, commented-out code, or "TODO later". No comments inside tests: the test name says what it checks.

**Bad:** `// loop over users and send email`. **Good:** `notifyUnverifiedUsers(users)`.
