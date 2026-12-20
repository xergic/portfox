# Changelog

Notable changes to Portfox. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## [2.1.0] - 2026-12-20

### Added

- Portfox now speaks Czech, French, German and Spanish. It follows your macOS language. To use another one just for Portfox, open System Settings > General > Language & Region > Applications.

### Fixed

- The idle server notification shows the limit you picked, such as 30m or 2h, instead of always saying an hour.
- A server started by Localfox is no longer marked as left over from an unrelated agent session.
- Hovering over a project in the menu shows its buttons without a background box behind them.

## [2.0.0] - 2026-12-20

### Added

- Press **⌘F** to find a service in the dashboard or **⌘K** to open quick actions for the selected service.
- Press **⌥⌘I** to give the service list the full window or bring the inspector back. Portfox remembers your choice.

### Changed

- The redesigned dashboard groups services by project and category in the sidebar. Sort the table by service, project, port, PID or who started the service. Inspect HTTP responses and the process tree below the table.
- Portfox has a new teal fox app icon and a matching menu bar icon. The menu opens in a native macOS popover anchored to the fox.
- The new Preferences toolbar groups settings by task. Adjust them with native macOS switches and pickers.

### Fixed

- The dashboard appears in the Dock and ⌘Tab while open. Opening it again restores a minimized window and brings About or Preferences forward. Closing the dashboard leaves Portfox running in the menu bar.
- Database storage folders no longer appear as project names. Services in the same project show their subfolders so you can tell them apart.

## [1.9.0] - 2026-12-19

### Added
- Use the new `portfox` CLI to find a dev server for the current Git worktree, inspect a port, and spot duplicate servers or leftover agent processes. It works with the menu bar app closed.
- Open **Agent integrations** in the dashboard to install the CLI and skills for Codex, Claude Code and Cursor, or connect and test the built-in MCP server.
- MCP connections start read-only. With management enabled, an agent can stop a specific dev server after verifying its identity and confirming the stop. [Setup guide](https://github.com/xergic/portfox/blob/main/docs/agent-integrations.md)

## [1.8.4] - 2026-12-17

### Fixed
- Long badges now stack when space is tight, keeping service icons, port numbers and the selected row inside the dashboard sidebar.

## [1.8.3] - 2026-12-12

### Added
- Preferences > Appearance > Show versions controls project and service versions in the menu and dashboard. Versions are visible by default.

### Changed
- The menu footer keeps Dashboard and Preferences in reach. About, Stop All and Quit are in the More menu.
- The dashboard groups counts by service type and puts actions, resource usage and uptime above the process details.

### Fixed
- The refresh button stays in place when service counts change or the freed-memory label appears. Long summaries wrap below the toolbar.

## [1.8.2] - 2026-12-10

### Added
- Portfox now recognises servers started by Antigravity, OpenCode, Gemini CLI, Cursor and Grok Build, as well as Claude Code and Codex.
- A row shows the agent that started it as the agent's logo, in its brand colours. An ended session adds an amber "Ended". Settings > Appearance > Agent badges switches back to names.
- When any server is marked Orphaned, Ended or Duplicate, a bar above the footer offers to stop all of them at once.
- "Show agent leftovers" in Settings > Filtering lists processes an agent left running that hold no port, such as a test watcher, with their memory and a Stop button.
- `portfox-scan --leftovers` prints the same list.

### Changed
- A server is called ended as soon as the agent Portfox saw above it exits, even while other sessions of the same agent are open.

## [1.8.1] - 2026-11-21

### Added
- When a new version is out, a bar above the bottom of the menu and of the dashboard sidebar says so. Click Update… to see what changed and install it. The update window no longer opens on its own over your work.

### Fixed
- Installing an update from About or Settings now restarts Portfox on the new version. It used to keep the old version running.

## [1.8.0] - 2026-11-17

### Added
- After a stop, the popover and the dashboard say roughly how much memory came back, such as "~850 MB freed". Only processes that really exited count.
- A server Claude Code or Codex started shows how long it has been idle, such as "Idle 45m", once it passes half the idle limit. The dashboard shows it too. This works without notification permission.
- "Warn about idle agent servers" has a limit picker: 30 minutes, 1, 2, 4 or 8 hours. The default stays at 1 hour.
- A server whose Claude Code or Codex session ended reads "Claude Code · ended" or "Codex · ended" instead of Orphaned. The tooltip and the dashboard show the session's title when the agent recorded one.

### Changed
- The search field, buttons and header icons are a little larger, borders are lighter, and the segmented filter marks its choice with a raised segment instead of the accent colour.

## [1.7.1] - 2026-11-14

### Changed
- Preferences is split into categories in a sidebar: General, Appearance, Discovery, Filtering, Warnings and Applications. Ignored services are under Filtering.
- The DMG installer matches the look of the Portfox website.

## [1.7.0] - 2026-11-10

### Added
- A second copy of a dev server gets a Duplicate badge. That is the same framework running again in the same folder, usually because an agent started `pnpm dev` without noticing it was already up. The oldest copy is the original, and the dashboard names the port it is on, so you know which one to stop.
- "Warn about memory use" in Preferences › Warnings sends one banner when a dev server passes 4 GB, or all of them together pass 12 GB. A server's workers count toward its total. Pick other limits there, or turn it off. It is on by default but never asks for notification permission by itself, so it stays quiet until banners are allowed. Databases are left out.
- "Warn about idle agent servers" sends one banner when a server Claude Code or Codex started has done nothing for an hour: under 1% CPU, workers included, and no new connection. The banner has a Stop button. Portfox never stops a server on its own. Time the Mac spends asleep does not count.
- A server Localfox started gets a Localfox badge, and Open and Copy URL use its `https://….localhost` domain instead of `localhost` and a port. The dashboard shows the domain too.

### Changed
- A server running from a git worktree is grouped under its own heading, with the branch beside the project name. Worktrees inside the main checkout, such as Claude Code's `.claude/worktrees/`, used to be filed under the main project.

## [1.6.1] - 2026-10-30

### Fixed
- A monorepo heading shows the repository's own name and icon. It used to take the name of one of its apps, such as "ingest", and that app's framework logo.
- A Next.js app with its icon at `src/app/icon.svg` or `src/app/apple-icon.png` shows that icon.

## [1.6.0] - 2026-10-26

### Added
- Portfox updates itself. It checks for a new version once a day and shows what changed before you choose to install it. Turn the daily check off, or check right away, in Preferences › General. About has a Check for Updates button too. Installs from Homebrew keep working with `brew upgrade`.
- "Compact rows" in Preferences › Appearance puts each service on one line, so more fit before the list scrolls. A row that does not fit on one line still takes two, and no badge is ever dropped.

### Changed
- A quieter look across the popover, the dashboard and Preferences. Services sit in flat rows divided by hairlines instead of cards, with tighter spacing and smaller section titles.

## [1.5.0] - 2026-10-23

### Added
- "Notify When It Is Up" sends one banner when something you are waiting on starts, then turns itself off. Set it on a stopped pinned row, on a port number you searched for that nothing is using, or with the bell in the popover header for the next server an agent starts. Click the banner to open the server. Portfox checks every 2 seconds while you wait, even with automatic refresh off, and gives up after 15 minutes. It works with "Notify when a service appears" off.
- Pin a project from the pin on its heading, or a single service from its right-click menu. Pinned services sit under a Pinned heading at the top, and pinned projects lead the project list. A pin whose service is not running stays as a dimmed row, so you can see what is missing.
- Rename a project from the pencil on its heading, for example `wishfox-api` to "Wishfox API". The name shows in the popover, the dashboard, search and banners. Save an empty name to bring the detected one back.
- Search matches every port a service binds, a pid, and the full command line. Type a range such as `3000-3999` to find anything listening inside it.

## [1.4.0] - 2026-10-20

### Added
- The popover has a search field. It matches port, name, project, folder, binary and container, and it takes the keyboard when the popover opens. ↑ and ↓ move through the list, Return opens the selected service, ⌘⌫ stops it, and Escape clears the search. The dashboard search also matches container names and images.
- "Notify When It Stops" on a service, from its right-click menu or the dashboard detail pane. When it stops without you pressing Stop, a banner says so. If Portfox can relaunch it, the banner has a Start Again button. Watched rows show a small bell.
- A service that listens on more than one port shows a "+1" count on its port. Hover it to see the other ports.
- Container rows carry a badge naming their runtime, such as Docker or OrbStack.
- Hovering a row swaps its pills for the actions, so the name, project and version stay readable. The actions are Open, Copy URL, Reveal and Stop. A web service that other devices on your network can reach also gets a QR code button, which opens it on your phone. "Copy LAN Address" is in the right-click menu.
- Web services show their HTTP status beside the port: green for 2xx, teal for redirects, orange for 4xx, red for 5xx. Hover it for the response time. Portfox sends one request when a service starts and when you open the popover or dashboard, never on a timer. Turn it off with "Check HTTP status" in Preferences.
- A global shortcut opens the popover from any app. The default is ⌃⌥P, and you can change it in Preferences › General.

### Fixed
- Containers run by Dory show up. Its port forwarder, `gvproxy`, was not recognised, and its `docker` CLI was not on the list Portfox runs. Podman uses the same forwarder, so it should benefit too, but that is untested.

### Changed
- Restart and Start Again open a clean terminal. The script clears the screen, prints "Started by Portfox in ~/your/project", and is named after the project instead of a random id.

## [1.3.1] - 2026-10-02

### Fixed
- A Claude Code or Codex badge no longer cuts off the service name or folder. When a row is too narrow for both, the badge moves to its own line.

## [1.3.0] - 2026-10-02

### Changed
- The preferences are redesigned to match the popover and dashboard. Settings sit in cards with sentence-case titles, and long descriptions wrap instead of being cut off.
- The ignored services list uses the same style.

## [1.2.0] - 2026-10-01

### Added
- Orphaned dev servers are flagged. A server whose launcher exited, such as a `workerd` left behind by a dead `wrangler dev`, gets an "Orphaned" badge and a count in the popover. It shows even when it only binds high ports. Restart is not offered for it.
- Dev servers started by Claude Code or Codex get a badge naming the agent.
- Claude Code plugin daemons, such as the `claude-mem` worker, are recognized. They list under a new "Agent tools" section with the plugin name and version. Restart and Stop All skip them.

### Changed
- The menu bar popover is redesigned. It has a header with the app icon, a status summary line, and services shown as cards.
- The dashboard is redesigned to match the popover, with a segmented filter, lighter cards and a cleaner process tree.
- Section titles and labels use sentence case in the system font. Versions, ports, PIDs and paths stay monospace.

### Fixed
- A plugin worker no longer lands in the project group of whichever Claude Code session started it.
- A process whose parent exited is no longer kept with its stale parent in the process cache.
- The scan rebuilds when a launcher exits but its server keeps running, so Stop no longer targets the dead launcher.
