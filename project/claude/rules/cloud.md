# Cloud sessions

A cloud session (`CLAUDE_CODE_REMOTE=true`) loads this repository but not the user's `~/.claude`. These are the rules it needs from there; anything else this project says wins.

- Talk to the user in Spanish. Everything versioned is in English, except PR descriptions, which are in Spanish.
- Before the first commit, run `git var GIT_AUTHOR_IDENT`. If it names Claude, tell the user first: the environment lacks `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`, `GIT_COMMITTER_NAME`, and `GIT_COMMITTER_EMAIL`. Never write their email in a file.
- Once the work is verified, commit, push the branch, and open the PR without asking. Ask before a merge, a push to `main`, or a deploy.
- For a new screen or a redesign, show an artifact and wait for the user's OK before coding it.
- There is no macOS here. Say what is left to check on the Mac (simulator, signing, a device).
- The first line of the closing message says **Terminado** or **Falta X**. Then, in plain words, what happened and what the user has to do. Technical details go last.
