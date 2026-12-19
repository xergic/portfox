---
name: portfox
description: Find macOS dev servers, port owners, duplicates and agent leftovers. Stop approved listeners.
---

Prefer MCP (read-only unless `--manage`). CLI: `portfox COMMAND --json`. Try `/Applications/Portfox.app/Contents/Helpers/portfox` before reporting a missing CLI.

- Before starting a server, check `find_service` (absolute worktree `path`) / `find [--cwd PATH]`. Reuse matches. Prefer `browserURL`. Empty means no visible match.
- `list_services` / `list`: visible services.
- `list_duplicates` / `duplicates`: later copies and `originalPort`.
- `list_leftovers` / `leftovers`: agent processes without listeners.

Get explicit user approval for the specific listener before stopping. Check all owners with `inspect_port` / `inspect PORT`. Verify project, PID, origin and sockets. Respect other sessions.

Send SIGTERM using the inspected `identity`:

- MCP: `stop_service` with `port`, `identity`, `confirm: true`.
- CLI: `stop PORT --confirm --expect-identity ID`.

On refusal or identity change, reinspect and ask again. Never bypass with shell kill.
