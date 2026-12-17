---
name: no-comments
description: Remove the comments a change added that don't earn their place and fix the code they were excusing. Spawns the comment-sicko subagent on the diff, then applies its accepted findings. Run before review or commit, or when the user asks to strip comments.
license: MIT
metadata:
  author: momotombodevs
  version: "1.1.0"
  adapted-from: https://github.com/cursor/plugins/tree/main/pstack (MIT)
---

# No comments

**Scope:** the files the user names, otherwise the diff against the base branch (`develop` when the repository has it, otherwise the default branch), including uncommitted changes.

1. Spawn `comment-sicko` with the scope. Don't restate its rules.
2. Check its report against the diff. Reject findings outside the scope, and deletions of comments that state a true constraint (`momotombo-mode` principle `code-says-what`). Everything else stands.
3. Delete the accepted comments.
4. For each `MUST KILL` symbol, make the code obvious without prose: rename it, extract it, give it a type, or remove the workaround the comment was excusing (`momotombo-mode` principles `code-says-what` and `fix-root-causes`). Stay inside the scope; list larger reshapes as open work.
5. For a constraint the report says a test, type, or lint rule could enforce, encode it when that is in scope and delete the comment; otherwise keep the comment.
6. Run the checks that cover the changed files.

**Reply:** comments removed (count), `MUST KILL` symbols reshaped, constraints encoded, and what is left open.
