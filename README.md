<p align="center">
  <img src="docs/images/app-icon.png" width="128" height="128" alt="Portfox app icon">
</p>

<h1 align="center">Portfox</h1>

<p align="center">
  A macOS menu bar app that shows what is listening on your local ports,<br>
  which project and which coding agent it belongs to, and lets you stop it.
</p>

<p align="center">
  <a href="https://github.com/xergic/portfox/releases/latest">Download</a> ·
  <a href="https://portfox.kandera.cz">Website</a> ·
  <a href="https://github.com/xergic/localfox">Localfox</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/popover-dark.png">
    <img src="docs/images/popover-light.png" width="404" alt="The Portfox menu bar popover, listing dev servers grouped by project, each marked with the logo of the coding agent that started it, one whose Antigravity session ended, and the databases running beside them, each with its port">
  </picture>
</p>

Discovery works from processes, not from port numbers, so custom ports need no configuration.

Agents leave servers behind. Portfox marks every server Claude Code, Codex, Antigravity, OpenCode, Gemini CLI, Cursor or Grok Build started, tells you when that agent's session has ended, and stops everything left behind in one click.

## Install

```sh
brew install --cask xergic/tap/portfox
```

Or download the DMG from [Releases](https://github.com/xergic/portfox/releases/latest). Every release is signed with a Developer ID and notarized by Apple, so it opens without a Gatekeeper warning.

Portfox needs macOS 15 or later on Apple Silicon.

Remove it with `brew uninstall --cask portfox`. Add `--zap` to delete its preferences too.

## Agent integrations

Open **Settings → Agents** to install or remove the CLI and individual skills.
The skills link into `~/.agents/skills` for Codex, `~/.claude/skills` for Claude Code
and `~/.cursor/skills` for Cursor. Add `~/.local/bin` to your PATH if needed.

Use **Connect** for each MCP client. Start with **Connect read-only**. Choose
**Allow management** only for clients you trust to control local services.
The app uses the Codex and Claude Code CLIs for user-level changes and updates
`~/.cursor/mcp.json` for Cursor. Install the relevant CLI in `~/.local/bin` or
via Homebrew. MCP uses the bundled executable directly, so it works without
the shell link or skill.

**Test MCP** starts the bundled server and verifies initialization and tool
discovery. To change access, remove the connection and reconnect in the desired
mode. Restart the client to apply changes, including revoking access from
already running sessions. Removal also works for matching manual setups.
A different command, custom options or unrelated links are left alone.

### Manual CLI and skill setup

The app includes the `portfox` CLI. It can scan without the app running. To put
the CLI on your PATH and make the skill available to agents:

```sh
mkdir -p "$HOME/.local/bin" "$HOME/.agents/skills"
ln -s /Applications/Portfox.app/Contents/Helpers/portfox "$HOME/.local/bin/portfox"
ln -s /Applications/Portfox.app/Contents/Resources/skills/portfox "$HOME/.agents/skills/portfox"
```

Use `~/.claude/skills` in place of `~/.agents/skills` for Claude Code. Add
`~/.local/bin` to PATH if needed and adjust the app path if you installed it
outside `/Applications`.

```sh
portfox list
portfox find --cwd ~/Work/my-project --json
portfox inspect 3000 --json
portfox duplicates
portfox leftovers
portfox stop 3000 --confirm --expect-identity ID
```

Replace `ID` with the listener identity from `inspect` to pin the stop to that
process. Stop requires `--confirm` and sends SIGTERM only to a uniquely resolved,
project-backed host development listener. Run `portfox --help` for command
syntax. With `--json`, results go to stdout and errors go to stderr with nonzero
exit status.

## MCP server

For manual setup, use the stdio command `/Applications/Portfox.app/Contents/Helpers/portfox`
with arguments `["mcp"]`. Adjust the path if you moved the app. Portfox does
not need to be open. The server only communicates over standard input and output.

- `list_services`, `find_service`, `inspect_port`, `list_duplicates` and
  `list_leftovers` are available by default. Give `find_service` an absolute
  checkout `path`. Pass a numeric `port` to `inspect_port`.
- `["mcp", "--manage"]` also enables `stop_service`. It requires the numeric
  `port`, the listener `identity` returned by inspection and `confirm: true`.
  Only the verified listener receives SIGTERM. No process tree is swept.
- Run `portfox mcp --check` or `portfox mcp --manage --check` to test discovery
  without scanning or stopping services.

## Requirements for building

- macOS 15 or later
- Apple Silicon
- Xcode 26.3 or later
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) and [SwiftLint](https://github.com/realm/SwiftLint), both via `brew install xcodegen swiftlint`

## Build and run

```sh
make run      # build and launch the menu bar app
make test     # run the core test suite
make scan     # resolve services on this machine, no GUI
make lint     # SwiftLint
make archive  # package an arm64 build to hand to someone
```

`Portfox.xcodeproj` is generated from `project.yml` and is not in version control. Run `make gen` after changing the project definition.

## Packaging a build to share

```sh
make archive              # version from the latest git tag
make archive VERSION=0.2.0
```

This writes `dist/Portfox.app` and `dist/Portfox-<version>.dmg`, both arm64 only, and fails if the binary carries any other architecture. `dist/` is wiped on each run and is not in version control.

The build is ad hoc signed, not notarized, so macOS blocks it on another machine and offers no right-click Open. Whoever receives it clears the quarantine flag once:

```sh
xattr -dr com.apple.quarantine /Applications/Portfox.app
```

Launch at login also needs a real signature, so it fails on this build. Push a `vMAJOR.MINOR.PATCH` tag instead when either matters. `.github/workflows/release.yml` signs with a Developer ID, notarizes, staples and publishes a DMG that installs with no warnings.

## Layout

`PortfoxKit` is a SwiftPM library holding the whole pipeline. The app target is a thin SwiftUI shell.

| Path | Holds |
| --- | --- |
| `Sources/PortfoxKit/` | The pipeline. No SwiftUI and no UI state. |
| `Sources/portfox-scan/` | The command line tool over the same pipeline. |
| `App/Portfox/` | The SwiftUI app: state, views, theme, snapshot renderer. |
| `Tests/PortfoxKitTests/` | Tests for the kit. |
| `Tools/` | Icon fetching, app icon generation, and release packaging. |

## Architecture

One scan runs one pipeline. Each stage narrows raw sockets into something the UI can name.

```
ListenerScanner → ProcessInspector → ProcessTree → ProjectResolver
    → DetectionEngine → ListenerClassifier → IconResolver → ServiceRepository → SwiftUI
```

- **ListenerScanner** asks `lsof` for TCP sockets in LISTEN state. It needs no privileges and only ever returns the current user's processes.
- **ProcessInspector** reads every process's parent, owner and start time from `sysctl`, then reads the expensive fields (executable, argv, working directory) for listeners and their ancestors only.
- **ProcessTree** answers ancestors, descendants and the logical root, stopping at a shell, a terminal or an app bundle.
- **ProjectResolver** walks up from the working directory looking for a manifest such as `package.json` or `pyproject.toml`.
- **DetectionEngine** scores every detector and takes the winner, breaking ties toward the more specific service type.
- **ListenerClassifier** sorts each service into a development service, infrastructure, a probable developer process, or system noise.
- **ServiceRepository** is an actor that owns the pipeline and its caches. A tick whose socket set has not moved returns the previous result instead of rebuilding it.

Every stage takes and returns plain value types, and no stage imports SwiftUI. `portfox-scan` drives the identical pipeline from the command line, so detection can be developed and verified without launching the GUI.

## The dashboard

The popover footer opens a dashboard window.

A searchable, filterable service list sits on the left. The right pane shows everything known about the selected service: process metadata (PID, executable, working directory, resident memory), an HTTP inspection panel, and the process ancestry with its child workers, one row per process, each labelled by its role:

- Parent Shell for a boundary process (a shell, terminal or supervisor), never walked through or signalled.
- Runner for a wrapper such as `pnpm` or `nodemon`.
- Listener for the service itself.

The row Portfox would actually signal on Stop is badged "stops here".

## Agent servers

A server an agent started carries the agent's mark in its row. Portfox finds the agent two ways. The agent's own process sits above the server: `claude`, `codex`, `agy`, `opencode`, `grok`, `cursor-agent`, or `node` running `gemini`. Or the server's environment carries the variable the agent sets on everything it runs, such as `CODEX_THREAD_ID` or `ANTIGRAVITY_AGENT=1`. The environment is what still names the agent after its session is gone.

The Cursor and Antigravity apps are never matched by themselves. A server you start by hand in Cursor's terminal has the same parent as one its agent starts, so only the agent's variable counts.

When the session ends and the server keeps running, the mark turns amber and reads "Ended". Portfox remembers the agent it saw above a server, by pid and start time, so it can tell when that exact session exits even for agents that leave no pid behind. Otherwise a session counts as ended only once no process of that agent runs at all. Gemini CLI runs as `node`, so its sessions are never called ended. Restart is not offered for such a server, the same as for an orphan.

The badge's tooltip and the dashboard name the session by its title when the agent recorded one. Claude Code's comes from `~/.claude/projects`, Codex's from `~/.codex/session_index.jsonl`. Settings > Appearance > *Agent badges* switches the marks back to names.

The agent marks come from [LobeHub Icons](https://github.com/lobehub/lobe-icons) (MIT). The trademarks belong to their owners.

### Left behind

When any row is marked Orphaned, Ended or Duplicate, a bar above the footer counts them and offers one Stop for all of them. It arms on the first press and fires on the second, like Stop All. Ignored services are never stopped from it.

### Agent leftovers

Not everything an agent leaves running holds a port. A `vitest --watch`, a `tsc -w` or an MCP server whose session crashed keeps running too. Turn on *Show agent leftovers* in Settings > Filtering, and a *Left running by agents* section lists every process that launchd adopted after its launcher exited and that carries an agent's variable in its environment. Each row shows the agent, the project, the memory it holds, and a Stop button on hover.

Codex kills a command's background children when the command ends, so a Codex leftover only shows up when something daemonized itself.

## Duplicate servers

A dev server running a second time from the same folder gets a Duplicate badge. That usually means an agent started `pnpm dev` without noticing it was already up, and the copy took the next port. The oldest process is the original and keeps its row clean. The dashboard names the port the original is on.

Two packages of one monorepo are not duplicates, because each runs from its own folder. Databases and daemons are never marked.

## Worktrees

A server running from a linked git worktree gets its own project heading, with the branch beside the name, or the worktree's name on a detached HEAD. This holds even when the worktree sits inside the main checkout, as Claude Code's `.claude/worktrees/` do. The main checkout carries no label, and a submodule is never mistaken for a worktree.

## Localfox

A server [Localfox](https://github.com/xergic/localfox) started carries `LOCALFOX_HOST` in its environment. Portfox reads it from the same kernel buffer as the command line, so it costs nothing extra. The row gets a Localfox badge, and Open and Copy URL use the domain. The HTTP status check still talks to `localhost` and the port, because it never leaves loopback. A value that is not a `.localhost` host is ignored.

## Settings

Settings live in a sheet inside the dashboard, replacing the old Settings window. The dashboard's toolbar opens it, and so does the popover footer, which opens the window and the sheet together.

- **Automatic refresh loop**: poll listening TCP sockets while a window is open. Off stops the timer entirely. With every window closed the loop drops to one scan a minute, which is only there to keep the menu bar count current.
- **Polling interval**: 1s, 2s or 5s, used while a window is open. Disabled while automatic refresh is off.
- **Show count in menu bar**: draw the number of active services next to the icon. Off leaves the glyph alone.
- **Agent badges**: Icon or Name, how a row shows the agent that started it. Icon is the default. Orphaned is a word in both.
- **Service list layout**: Service or Project, which fact leads each row. Daemons and databases always stay service-first, since their resolved project is an accident of where they run.
- **Show uptime**: how long each service has been running, beside its folder. Read at scan time, so it ages in jumps rather than counting seconds.
- **Show CPU usage**: percent of one core, listener and workers together, as Activity Monitor counts it. It is measured between two scans, so it stays blank with the refresh loop off.
- **Show all listeners**: include background system ports such as CUPS or mDNSResponder.
- **Show agent leftovers**: list processes a coding agent left running that hold no port. Off by default. See [Agent leftovers](#agent-leftovers).
- **Hide infrastructure and daemons**: leave out databases, daemons and anything without a project, and drop them from the counts. Hides the whole *Infrastructure & Daemons* section and the dashboard's DB chip along with it. Like ignoring, it is a preference of the app, so `portfox-scan` still lists them.
- **Group related services by project**: fold sibling repositories under their shared parent directory.
- **Ignored services**: the list of services you have hidden, each with a remove button. Right-click any service and choose *Ignore Service* to add one. Ignored services leave the popover, the dashboard, the menu bar count and the memory total. An ignored service that is running can also be un-ignored from the *Ignored* chip in the dashboard sidebar.
- **Warn about memory use**: one banner when a dev server passes a limit (2, 4 or 8 GB), or all of them together pass one (8 to 24 GB). A server counts its workers. On by default, but it never asks for notification permission by itself, so it posts only once banners are allowed. It keeps measuring with every window closed, once a minute, so it needs the automatic refresh loop.
- **Warn about idle agent servers**: one banner with a Stop button when a server a coding agent started has been idle for an hour, or 30 minutes to 8 hours if you pick another limit. Idle means under 1% CPU, workers included, and no new connection to its port. Sleep does not count. Portfox never stops it on its own. Same notification rules as the memory warning. Once a server is idle for half the limit, its row shows how long, such as "Idle 45m". That label needs no notification permission.
- **Editor** and **Terminal**: which app *Open in…* uses. Only apps installed on this Mac are listed. The editor opens the repository, the terminal opens the directory the service actually runs in.
- **Launch at login**: start Portfox automatically when you log in.
- **Share anonymous usage data**: send anonymous usage counts to TelemetryDeck. On by default. See [Privacy](#privacy).

## Stopping and restarting

Right-click a service for *Restart*, or press it in the dashboard header. Portfox
stops the service, then hands its own command line to your terminal, which opens
a window running it again in the same directory.

The command is rebuilt from the service's *logical root*, the same process Stop
signals, so `pnpm dev` comes back as `pnpm dev` rather than as the inner node
server. It runs through `zsh -l`, so nvm, direnv, asdf and mise are all back in
place. A plain respawn would inherit Portfox's own environment, and a
version-managed runtime would simply be missing.

Relaunching in a terminal rather than in the background is deliberate. The logs
stay visible, Ctrl-C still stops it, and the server does not die with Portfox.

Portfox refuses to restart rather than guess:

- Databases and daemons. Homebrew, DBngin and Docker bring their own back, so a
  hand-relaunched copy would end up unmanaged beside the supervised one.
- Anything whose working directory or command line could not be read, whose
  directory has been deleted, or whose binary is gone after an upgrade.
- A shell or terminal session, which Stop already refuses to signal.

Restart needs a terminal that runs a script handed to it. Terminal, iTerm2 and
Warp were tested doing so. For any other terminal the menu offers *Stop and Copy
Command* instead, which stops the service and leaves the command on the
pasteboard.

**Stop All** sits in the popover footer once two or more services are listed. It
arms on the first press and fires on the second, because a `MenuBarExtra` popover
closes the moment focus leaves it and a modal confirmation would arrive after the
list it was asking about had gone.

After any stop, the summary line says roughly how much memory came back, such as
"~850 MB freed", for a few seconds. It counts only processes that really exited,
measured just before the signal.

## The scan CLI

```sh
swift run portfox-scan             # grouped service list, the popover's view
swift run portfox-scan --raw       # every listener with pid, port, exe, argv, cwd
swift run portfox-scan --diagnose  # explain how each listener was resolved
swift run portfox-scan --all       # include listeners classified as system noise
swift run portfox-scan --leftovers # processes an agent left running without a port
swift run portfox-scan --json      # machine readable
swift run portfox-scan --stop 3000 # SIGTERM the service on a port
```

## Adding a service detector

Detectors are declarative rows, not code. Adding one costs three edits:

1. A case in `ServiceType`, with its display name, category and default ports.
2. A row in the relevant file under `Sources/PortfoxKit/Detection/Detectors/`.
3. An entry in `Tools/fetch-icons.py`, either in `ICONS` or in `NO_BRAND_ICON` with a reason, then `python3 Tools/fetch-icons.py`.

`CatalogueGuardTests` fails the build if a type has no detector, no icon decision, or a threshold no combination of its signals can reach.

A row looks like this:

```swift
RuleBasedDetector(type: .nextJS, threshold: standardThreshold, signals: [
    .binPath("next", 100),
    .commandContains("next-server", 90),
    .configFile("next.config", 70),
    .dependency("next", 60),
    .defaultPort(3000)
])
```

Signals sharing a `group` are alternatives, so only the strongest match scores and the group counts once toward confidence. Command-ish helpers default to the `command` group, port helpers to `port`.

Command matching is word-boundary aware. A command line is mostly filesystem paths, so plain substring search labels `ngrok` as Angular (`/bin/ng`) and `vitepress` as Vite. `String.containsToken` requires a non-word character on each side of the match.

`defaultPorts` is ordered by usefulness, not numerically. When a service binds several of its own defaults, the first one wins the port pill, so Mailpit shows its web UI on 8025 rather than SMTP on 1025.

Every detector must produce at least one match in its `requiredGroup`, which defaults to `command`. Project evidence alone never identifies a service. Without that rule, `adb` running inside an Expo project was reported as Expo.

## How stopping works

Stop sends `SIGTERM` to the service's *logical root*, not to the process holding the socket. For `pnpm dev` that is the `pnpm` process, so the task runner does not survive its child.

The walk up the process tree stops hard at an interactive shell, a terminal emulator or any application bundle. Signals are never sent to a process group, because a dev server started from a terminal shares its group with your shell.

Children that outlive their parent are swept with the same `SIGTERM`. Anything that ignores that is reported by pid rather than escalated automatically. `SIGKILL` only ever happens when you ask for it.

## HTTP inspection

Inspecting a service sends one GET request to it and reads back the status, page title, `Server` header and latency. It only runs when you press Inspect. It never runs on the refresh tick, so opening the dashboard never touches a service that happens to be listening.

The request is refused unless the URL's host is `localhost`, `127.0.0.1` or `::1`, and it never follows a redirect. A 3xx response shows its `Location` header instead. Together those two rules mean a dev server cannot walk the probe off the machine or trap it in a redirect loop.

## Snapshots

Three flags render a surface to a file and exit, without a pointer or Screen Recording permission:

```sh
Portfox --snapshot out.png [--hover]        # the popover
Portfox --snapshot-dashboard out.png        # the dashboard window
Portfox --snapshot-prefs out.png            # the preferences sheet
```

Add `--light` for the light appearance, and `--demo` to render a fixed set of made-up services instead of this machine. The README screenshot is `--demo`, so it never shows a real project.

Preferences needs its own flag rather than sharing the dashboard's, because it is a sheet, and a sheet is a separate window that never renders inside its parent.

`ImageRenderer` lays out in a single pass and never draws scroll content, so every snapshot renders without its scroll container: the popover's list, the dashboard's panes, and the preferences sheet all carry the same `scrolls` escape hatch. That is also why the popover measures its own list height rather than letting the `ScrollView` size itself: inside a `MenuBarExtra` window a `ScrollView` has no intrinsic height and collapses to nothing. A `TextField` is NSTextField-backed and renders as a placeholder block under `ImageRenderer`, so the dashboard's search box draws its contents as flat text in snapshots instead.

## Privacy

Portfox uses [TelemetryDeck](https://telemetrydeck.com/privacy/) for anonymous usage counts. It is on by default.

What is sent:

- A session start, and one signal on the first run.
- One signal each time you stop, force stop, restart, inspect or ignore a service, or open the dashboard. Service signals carry the service type and category, such as `nextjs` and `web`.
- Details the TelemetryDeck SDK adds to every signal: a random install ID, stored on your Mac and sent hashed, the app and macOS version, Mac model, architecture, screen size, language, region, time zone, appearance and accessibility settings, and usage totals such as the session count and the date of the first session.

What is never sent: service or project names, paths, ports, process ids, command lines, hostnames, URLs or container names.

To turn it off, clear *Share anonymous usage data* in Settings. It takes effect at once. Snapshot renders never send anything.

Only the official release builds report. The TelemetryDeck app ID is injected by the release workflow, so a build from source or a fork sends nothing.

## Known limitations

- Only processes owned by the current user are visible. A database installed as a root daemon will not appear.
- Working directory and resident memory lookups fail for hardened-runtime processes, along with the other libproc fields. Those services still appear, without a project or a memory reading.
- A service whose type is `.unknown` never gets a `localURL`, so it can never be HTTP-inspected even when it obviously serves HTTP.
- Dynamic `app.config.js` and `app.config.ts` are not evaluated, only their static JSON equivalents.
- Ignoring is a preference of the menu bar app, so `portfox-scan` still lists and can still stop an ignored service. That is deliberate: the CLI reports the machine, not your filters.
- An ignore is matched by port plus project directory, or port plus executable path for a service with no project. Move a project or change its port and the ignore no longer applies.
- A service whose ports are all ephemeral is hidden by default. That is what orphaned `workerd` children look like. Turn on *Show all listeners* to see them.
- Launch at login needs a signed build. It fails on a local ad hoc one.
- Restart only works with a terminal that runs a script handed to it. Terminal, iTerm2 and Warp do. Anything else gets *Stop and Copy Command*.
- CPU is measured between two scans, so it reads blank while automatic refresh is off.
- macOS withholds the environment of an Apple platform binary, such as `/usr/bin/python3`, so a server running one never shows as started by Localfox.
- An idle server is judged on samples a minute apart with every window closed. A short request that opens and closes between two samples counts only through the CPU it cost.

## Contributing

Portfox is open source under the MIT license. Issues and pull requests are welcome.

### Getting set up

```sh
brew install xcodegen swiftlint
make test     # confirm the toolchain works
make run      # build and launch
```

`make scan` runs the whole detection pipeline in the terminal. Use it while working on detection, because it is far faster than launching the GUI.

### Before you open a pull request

```sh
make lint     # must be clean
make test     # must pass
make snapshot # after any UI change, then look at snapshots/
```

New behaviour in `PortfoxKit` needs a test. The kit is pure value types with injectable dependencies, so nearly everything is testable without a running machine. `Tests/PortfoxKitTests/Fixtures/live-machine-scan.txt` is a recorded `lsof` sweep used by the regression tests, so detection changes can be checked against a real machine.

The app target has no tests. Verify UI changes with `make snapshot`.

### House rules

- Swift 6 language mode with complete strict concurrency. Do not weaken either.
- `PortfoxKit` never imports SwiftUI or AppKit. If a change needs UI types in the kit, the change belongs in the app.
- Preferences belong to the app, not the kit. The kit reports the machine as it is, which is why `portfox-scan` still lists a service you ignored in the app.
- Nothing touches a user's dev server on the refresh tick. The HTTP probe only runs when the user presses Inspect.
- Comments explain a non-obvious *why*, usually naming the bug that forced the decision. Do not add comments that restate the code.
- `Portfox.xcodeproj` is generated and not in version control. Change `project.yml` and run `make gen`.

### Commits and pull requests

Commit messages use [Conventional Commits](https://www.conventionalcommits.org/), one short sentence, no body:

```
feat(dashboard): add a process tree card
fix(detection): stop labelling ngrok as Angular
```

A pull request should say what the change does and why, not how. Mention any trade-off you made.

The easiest first contribution is a new service detector. See *Adding a service detector* above.

## License

[MIT](LICENSE). Copyright (c) 2026 Ondra Kandera.

## Icons

Framework logos come from [simple-icons](https://github.com/simple-icons/simple-icons), whose icon paths are CC0. The trademarks belong to their owners and are used only to identify the software each service is running. Regenerate with `python3 Tools/fetch-icons.py`.
