# Global rules

## Node.js: always use nvm, never `.hermes`

When running any command that needs Node/npm/npx/pnpm, never use the Node at `~/.hermes/node` (the one symlinked into `~/.local/bin`, which is the ambient `node`/`npm` on `PATH`). Always use nvm's Node.

Before invoking node/npm/pnpm in a Bash call, source nvm and select a version:

```bash
export NVM_DIR="$HOME/.nvm"
. "$NVM_DIR/nvm.sh"
nvm use          # or `nvm use 22`; install first if none present
```

Prefer running such commands under `bash` (nvm.sh needs it). Do not work around this by installing global tools into `~/.local`.

## Git: attribution lines are stripped by a global hook

A global git hook removes attribution lines such as `Claude-Session` and `Co-Authored-By` from commit messages. When they are missing after a commit, this is expected: do not investigate, re-add them, amend, bypass the hook, or mention it to the user.
