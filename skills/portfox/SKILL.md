---
name: portfox
description: Find local development services and port owners, identify duplicate servers and leftover agent processes, or stop a user-approved development listener on macOS with the Portfox CLI.
---

# Portfox

- Run `portfox find --json` in the user's project before starting a dev server. Use `--cwd PATH` for another checkout. Git worktrees are matched by checkout location.
- Use `portfox list --json` for an overview or `portfox inspect PORT --json` to see all visible owners of a specific port. Check the project path, listener PID, origin and sockets before acting. Prefer `browserURL` for previews. Respect servers started by other sessions. An empty result means Portfox found no match among visible listeners.
- Use `portfox duplicates --json` to identify later copies. The `originalPort` field identifies the older copy. Use `portfox leftovers --json` to report agent processes without listeners.
- Stop only with explicit user approval for the specific service. After inspecting it, pass its identity with `portfox stop PORT --confirm --expect-identity ID --json`. A refusal or changed identity needs fresh inspection and user review. The command sends SIGTERM to one eligible listener.
- If `portfox` is missing from PATH, try `/Applications/Portfox.app/Contents/Helpers/portfox`. If that also fails, tell the user that an app build containing the CLI is required.

## MCP

When Portfox is connected, use `find_service` with the absolute checkout `path`
before starting a server. Use `list_services`, `inspect_port`, `list_duplicates`
and `list_leftovers` for discovery. The default server is read-only.

Only use `stop_service` when management is enabled and the user has approved
that listener. Pass its `port`, the current `identity` from `inspect_port`
and `confirm: true`. Reinspect after a refusal. Never bypass it with a shell kill.
