# Minimize reader load

**When:** shaping code, or code is hard to follow.

- Count the layers between a question and its answer, and remove the ones that add nothing. Inline one-caller wrappers that only forward a call.
- Shrink mutable scope and hidden state the reader must keep in their head.
- Use classes where they carry weight (an Action, a value object, an adapter at a seam, `principles/deep-modules.md`) and plain functions and data elsewhere; no inheritance hierarchies for code reuse. Prefer early returns over nesting.
- Keep related code together; split a file when it holds unrelated things, not when it is long.

**Bad:** controller → service → manager → helper, each forwarding one call. **Good:** the controller calls the one Action that does the work.
