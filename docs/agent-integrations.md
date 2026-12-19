# Using Portfox with coding agents

The CLI and MCP server work even when the Portfox menu bar app is closed.

## Connect your agent

1. Open the dashboard and click **Agent integrations** at the bottom of the
   sidebar. **Preferences → Agents** opens the same page.
2. Choose how you want the agent to work. You can use either option or both.

   | Option | Setup | What it does |
   | --- | --- | --- |
   | CLI and skill | Click **Install** next to `portfox` and your client’s skill. | The skill teaches a shell-capable agent when and how to run the CLI. |
   | MCP | Click **Connect…** beside your client, then **Connect read-only**. | The client discovers tools through the Model Context Protocol. It launches the bundled executable directly. |

3. Restart the client and open a session in a project. Try this prompt.

> Find the dev server for this checkout. Tell me its URL, port and which agent started it, if known. Leave everything running.

For the CLI, run `portfox find --json` in a terminal to compare results.
For MCP, click **Test MCP** to check that the bundled server starts and
lists the expected tools. Then check the tool list in the client itself.
The test runs without reading your projects or starting any services.

## Access and privacy

Read-only MCP lets the client inspect local development information.
Choose **Allow management** only if you want the client to stop a verified
development listener.
The MCP setting applies to that connection. A client with separate shell
access can still run CLI commands. Keep approval prompts enabled for actions
that change running services.

Discovery can reveal local paths, process IDs, ports and agent names. The
CLI and MCP results omit raw command lines and environment variables.

## Find and reuse a server

Run these from your checkout. Replace `3000` with the port you want to inspect.

```sh
portfox find --json
portfox inspect 3000 --json
```

Check the working directory and `projectRoot` before using a result. Linked
Git worktrees are separate checkouts. A monorepo can have several services
in the same checkout. Prefer `browserURL` when present. It uses the Localfox
domain when Portfox can identify one.

| Task | CLI | MCP tool and inputs |
| --- | --- | --- |
| List visible services | `portfox list` | `list_services` |
| Find a checkout’s servers | `portfox find --cwd ~/Work/shop` | `find_service` with absolute `path` |
| Inspect a port | `portfox inspect 3000` | `inspect_port` with numeric `port` |
| Find duplicate servers | `portfox duplicates` | `list_duplicates` |
| Find agent processes without listeners | `portfox leftovers` | `list_leftovers` |
| Stop one listener | `portfox stop 3000 --confirm --expect-identity ID` | `stop_service` with `port`, `identity` and `confirm: true` |

### Stop the right process

Inspect the port immediately before stopping. Confirm that the listener
belongs to the intended project and session. Replace `ID` above with the
exact `identity` from the matching service. MCP requires this value. Using
it on the CLI protects against a different process taking the port between
inspection and stop.

Portfox sends SIGTERM only to a uniquely identified, project-backed development
listener on the host. A refusal means you should inspect again. For a service
managed by Localfox, use Localfox to stop it so the route is cleaned up too.

## Manual setup

The examples assume `/Applications/Portfox.app`. Adjust the path if you
installed the app elsewhere. You can skip this section if you used the dashboard.

### CLI and skills

Create links once so they follow app updates. This example installs the Codex skill.

```sh
mkdir -p "$HOME/.local/bin" "$HOME/.agents/skills"
ln -s /Applications/Portfox.app/Contents/Helpers/portfox "$HOME/.local/bin/portfox"
ln -s /Applications/Portfox.app/Contents/Resources/skills/portfox "$HOME/.agents/skills/portfox"
```

For Claude Code, substitute `~/.claude/skills` for `~/.agents/skills` in both
commands. For Cursor, use `~/.cursor/skills`. Include `~/.local/bin` in your
shell’s `PATH`. Use `portfox --help` for syntax. With `--json`, results go to
stdout and errors to stderr with a nonzero exit status.

### MCP over standard input and output

For a client with a JSON `mcpServers` configuration, merge this entry into
the existing object. Keep your other servers. The CLI link and skill are optional.

```json
{
  "mcpServers": {
    "portfox": {
      "command": "/Applications/Portfox.app/Contents/Helpers/portfox",
      "args": ["mcp"]
    }
  }
}
```

For management access use `["mcp", "--manage"]`. To test discovery in a
terminal, run `portfox mcp --check` or `portfox mcp --manage --check`.
Running `portfox mcp` alone waits for a client to send requests.

## Troubleshooting and removal

- **CLI not found.** Run `/Applications/Portfox.app/Contents/Helpers/portfox --help`.
  If that works, check the link and `PATH` in the terminal your agent uses.
- **Unavailable.** Click **Details**. The dashboard uses the Codex and Claude
  Code CLIs to manage user-level connections. Install the relevant command in
  `~/.local/bin`, `/opt/homebrew/bin` or `/usr/local/bin`. Cursor uses
  `~/.cursor/mcp.json` directly.
- **Already in use.** Inspect the existing link or server configuration.
  Portfox leaves conflicting entries in place. Click **Refresh** after fixing them.
- **Change or revoke access.** Click **Remove…** on the connection, confirm,
  then reconnect with the desired access if needed. Restart the client to
  end existing sessions. CLI and skill links have their own removal controls.
  Matching manual entries can also be removed this way. Remove integrations
  before moving or uninstalling the app.
