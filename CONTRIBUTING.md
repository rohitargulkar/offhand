# Contributing to Freefall

Several agents work on this repo at once. To keep them from stepping on each other:

1. **One branch per agent or task.** Name it after the work: `voice/mic-key-fix`, `captions/wrap-long-lines`.
2. **One git worktree per branch.** Each agent works in its own folder, never in the main clone:
   ```bash
   git worktree add ../freefall-<task> -b <area>/<task> origin/main
   ```
   Remove it when the branch is merged: `git worktree remove ../freefall-<task>`.
3. **Small commits** with clear messages that say what changed ("Retry mic key once after timeout", not "fixes").
4. **Pull requests into `main`.** Open a PR for every branch; say what changed and how you tested it (which `test/*.sh` you ran).
5. **No direct pushes to `main`.** Rohit approves every merge.
6. **Never commit secrets or personal data:** API keys, tokens, `.env` files, logs, screenshots, recordings or anything from `~/.freefall`. Check `git status` and `git diff --staged` before each commit.
7. **The repo is private** and stays private.
