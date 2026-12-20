# CLAUDE.md

Project instructions for Portfox. Read `README.md` for the user-facing description.

## What this is

A macOS 15+ menu bar app that lists local TCP listeners, identifies which dev
service each one is, resolves its project, and can stop it. Swift 6, SwiftUI,
strict concurrency. The app target uses TelemetryDeck, KeyboardShortcuts for
the global shortcut and Sparkle for updates.

`WindowPresenter` owns the `NSStatusItem` and transient `NSPopover`. Install it
after launch and pass the scene's `openWindow` action. The dashboard starts
suppressed. Opening it switches to regular activation, restoring it if minimized.
Keep observing close on the same window, since SwiftUI can reuse it on reopen.
Closing returns the app to menu bar only. About and Preferences are dashboard sheets.

**Agent integrations** live in `AgentPreferences` and the kit's `Integrations/`.
Only the bundled CLI links the Swift MCP SDK. Keep management tools behind
`portfox mcp --manage` and check both modes with `--check`. Exercise configuration
changes in a temporary home with isolated agent config paths.

## Commands

```sh
make run      # regenerate the project, build, relaunch the app
make test     # swift test, the whole kit suite
make scan     # run the pipeline headless (./.build/debug/portfox-scan)
make lint     # SwiftLint, must stay clean
make gen      # regenerate Portfox.xcodeproj from project.yml
make snapshot # render popover, dashboard, preferences and about to snapshots/
make strings  # sync new UI strings into the string catalog
make archive  # arm64 ad hoc signed Release app and DMG into dist/
```

Run `make lint` and `make test` after every code change. Run `make snapshot`
after a UI change and look at the PNGs.

`Portfox.xcodeproj` is generated and git-ignored. Never edit it. Change
`project.yml` and run `make gen`.

`snapshots/` and `dist/` are git-ignored. Do not commit PNGs or build output,
except the README images in `docs/images/` (see Snapshots).

## Layout

| Path | Holds |
|---|---|
| `Sources/PortfoxKit/` | The whole pipeline. No SwiftUI, no AppKit, no UI state. |
| `Sources/portfox/` | Bundled user CLI over the same pipeline. |
| `Sources/portfox-scan/` | Developer diagnostics over the same pipeline. |
| `skills/portfox/` | Bundled agent skill for the user CLI. |
| `App/Portfox/` | SwiftUI shell: `AppState`, `DashboardState`, views, theme. |
| `App/Portfox/Telemetry.swift` | The only TelemetryDeck call site: a typed `Signal` enum and the opt-out. |
| `App/Portfox/ProcessMetrics.swift` | Memory and CPU by pid, deliberately outside `ScanResult`. |
| `App/Portfox/ExternalApps.swift` | Which editors and terminals are installed, and how to launch one. |
| `Tests/PortfoxKitTests/` | Tests for the kit only. The app target has none. |
| `.github/` | CI on every push, the signed release pipeline on a tag. |
| `Tools/` | `fetch-icons.py` (simple-icons, LobeHub agent marks), `make-appicon.swift`, `make-dmg.sh`, `archive.sh`. |

## Architecture

```
ListenerScanner → ProcessInspector → ProcessTree → ProjectResolver
    → DetectionEngine → ListenerClassifier → IconResolver → ServiceRepository
```

- **ListenerScanner** shells out to `lsof -iTCP -sTCP:LISTEN -F pcntR`. Only the
  current user's sockets come back, which is the app's permission scope.
- **ProcessInspector** reads `sysctl(KERN_PROC_ALL)` for the skeleton, then
  libproc for the listeners and their ancestors only. Every field is optional,
  because hardened-runtime processes refuse `proc_pidinfo`.
- **ProcessTree** answers ancestors, descendants and the logical root. It stops
  at a *boundary* process (shell, terminal, `.app` bundle).
- **ProjectResolver** walks up from the working directory looking for manifests
  (`package.json`, `pyproject.toml`, and so on) and returns a `ProjectSnapshot`.
- **DetectionEngine** runs every `RuleBasedDetector` and takes the highest score,
  breaking ties toward the more specific `ServiceType`.
- **ListenerClassifier** buckets each service into `developmentService`,
  `infrastructure`, `probableDeveloperProcess` or `systemNoise`.
- **ServiceRepository** is the actor that owns the pipeline and every cache. It
  is the only stateful piece of the kit.

Every stage takes and returns plain `Sendable` value types. `portfox-scan`
drives the identical pipeline, so detection can be developed without the GUI.

## Rules

**The kit never imports SwiftUI.** If a change needs UI types in `PortfoxKit`,
the change is in the wrong layer.

**Signals carry no names, paths, ports or command lines.** `Telemetry.Signal` is a
closed enum, and its only parameters are `ServiceType` and its category. A
snapshot run never initializes the SDK. The SDK's `signal` builds a blank
manager when none exists, so `Telemetry.send` checks its own `isRunning` flag.
`PortfoxKit` and `portfox-scan` never import it.

**The app ID is not in the source.** `Info.plist` carries `$(TELEMETRY_APP_ID)`,
which only the release workflow sets, from the `TELEMETRY_APP_ID` repository
variable. A fork or a local build has an empty ID and never starts the SDK.

**The feed URL is not in the source either.** `SUFeedURL` is
`$(SPARKLE_FEED_URL)`, which only the release workflow sets, so a local build or
a fork never offers to replace itself with the release build. `Updater` creates
no controller without it, or in a snapshot run. The Sparkle private key lives in
the `SPARKLE_ED_PRIVATE_KEY` secret and reaches `generate_appcast` on stdin only.

**An update check closes the open sheet first.** AppKit refuses Sparkle's quit
while a sheet is attached, so an install started from About kept the old version
running in the dashboard. Every entry point calls `AppState.checkForUpdates()`,
which dismisses `presentedSheet` and checks from the sheet's `onDismiss`.

**A scheduled update never opens Sparkle's window.** The user driver declines
it, `Updater.pendingVersion` takes the version, and `UpdateBanner` shows above
the popover footer and the sidebar footer. Its click calls `checkForUpdates()`,
which brings up the standard window for the pending update. Sparkle's own daily
scheduler drives the checks. A timer of ours would compete with it. `--update`
draws the banner in a snapshot.

**Preferences live in the app, not the kit.** `IgnoredServices` and
`ProjectIconOverrides` are `UserDefaults`-backed app state. The kit reports the
machine as it is. This is why `portfox-scan` still lists an ignored service.

**Do not write to `@Observable` state unless the value moved.** `AppState`
compares before assigning. A blind write redraws the whole dashboard on a 1-2s
tick. New observable properties follow the same rule.

**Live numbers live in `ProcessMetrics`, not in `ScanResult`.** Memory and CPU
move on every sample. Inside the scan result they would make two scans of an
unchanged machine compare unequal and redraw the whole dashboard once a second.
They are read by leaf views (`MemoryLabels.swift`) so a tick redraws a `Text`.

**CPU is a delta, not a reading.** `proc_taskinfo` carries a cumulative counter,
so a percent needs two samples and a wall interval. That is why the first tick
after enabling it shows nothing, and why it stays blank with the refresh loop off.

**Compare a fresh scan against `rawResult`, never `result`.** `result` is the
ignore-filtered projection, so comparing to it differs forever once anything is
ignored, and the skip-the-redraw branch stops working.

**Nothing touches a user's dev server on the refresh tick.** A probe every tick
would log a request every two seconds, and `next dev` compiles a page on its first
hit. `HealthChecks` probes a web service when it appears and when a window opens,
never twice inside 30s, and only while "Check HTTP status" is on. Inspect probes
on demand. `HTTPProbe` refuses any host other than `localhost`, `127.0.0.1` or
`::1`, and never follows a redirect.

**A relaunch is built from the logical root, the same process Stop signals.**
`RelaunchCommand` quotes every argv entry into a `zsh -l` script, because the
command comes from another process and must never be read as shell syntax. The
login shell is what puts nvm, direnv, asdf and mise back. It refuses databases
and daemons outright: Homebrew and DBngin restart their own, and a hand-relaunched
copy ends up unmanaged beside the supervised one.

**Restart hands a `.command` file to a terminal, because a terminal cannot be
told to run something, only to open something.** Terminal, iTerm2 and Warp were
tested running one; `ExternalApp.runsHandedOverScript` records that. Anything
untested falls back to Stop and Copy Command rather than appearing to work.

**One container is one row, and none of them may be signalled.** Docker Desktop
publishes every container port through one host process, so `build` returns an
array: `ContainerAttribution` splits that process's sockets by host port and each
container gets its own `RunningService` with the forwarder as its
`listenerProcess`. That is shared, which is why `ProcessController` refuses any
row carrying a `container` outright. `ListenerClassifier` alone is not enough:
the Stop button is offered without asking whether a service is user-managed, and
an `nginx:alpine` row detects as `.web` and would otherwise be user-managed.

**`ContainerSnapshot` may hold nothing that moves while the container runs.** It
reaches `RunningService`'s synthesised `Equatable`, which is the comparison that
decides whether the dashboard repaints. `docker ps`'s `.Status` is the field this
forbids, and it is why container uptime is absent rather than approximated.

**`docker ps` runs only on a rebuild that found a forwarder listening.** The gate
is `ContainerRuntime.isForwarder` over the listener pids, so a machine with no
containers never spawns it at all, and the socket-set short circuit above means an
idle machine spawns it zero times rather than once per TTL. The known cost is that
an OrbStack container restarted on the same port produces a byte-identical socket
set, so its row stays stale until Refresh. Do not fix that by weakening the short
circuit.

**Origin walks plain ancestors, not `logicalRoot`.** `RunningService.origin` is
`.agentEnded(...)`, `.orphaned` or `.agent(...)`, in that order. An agent runs commands through a
shell, which is a boundary. Match the exact basename (`claude`, `codex`, `agy`,
`opencode`, `grok`, `cursor-agent`), never a substring, or `claude-mem` and
`codex-code-mode-host` match. Gemini CLI is a `node` script, so argv[1] names it.
Never match an IDE app (`Cursor`, `Antigravity`) as an ancestor: a server typed by
hand into its terminal has the same ancestry as an agent's.

**An ended session comes from the environment, never from argv.** Claude Code
sets `CLAUDECODE=1`, `CLAUDE_CODE_SESSION_ID` and `CLAUDE_PID`, Codex sets
`CODEX_THREAD_ID`, Antigravity `ANTIGRAVITY_AGENT=1`, OpenCode `OPENCODE=1`,
Grok Build `GROK_AGENT=1`, Gemini CLI `GEMINI_CLI=1` and Cursor `CURSOR_AGENT=1`
(the last two from vendor docs, the rest read off real children).
`ProcessInspector.environment(in:)` reads them after the arguments, so
`grep CODEX_THREAD_ID=x` is not a Codex child. A nested agent inherits the outer
one's variables, so Claude Code ranks last: it is the usual outer agent.
A marker with no live agent is `.agentEnded`, which outranks `.orphaned`. Claude
is alive when it is an ancestor *or* `CLAUDE_PID` is still a `claude`, because a
daemonized server leaves the tree while the session runs. That is why
`buildTree` details the marker's pid. No other agent records a pid, so a detached
server is called ended only when no process of that agent runs at all
(`AgentKind.processNames` against `runningProcessNames`, one sysctl). Gemini CLI
runs as `node`, so it is never called ended. OpenCode keeps a server alive between
sessions, so it is called ended only once that server is gone too. With any Codex open it keeps today's Orphaned or no badge, because
saying "ended" about a live session is worse than saying nothing. Session titles stay out of `ScanResult`:
they change mid-session, so `AppState.sessionTitles` holds them, filled off the
main actor.

**A launcher seen once is remembered.** `ServiceRepository.launchers` keeps the
nearest agent process above each listener, keyed by the listener's identity, and
checks it by pid and start time once the server has left the agent's tree. That
beats every marker guess, so it ranks first in `Lineage.origin`. It is not a
cache: `forgetEverything` leaves it alone, and only the listener exiting drops it.
Each agent alive at the last rebuild is also checked every tick, because a shell
above a server can outlive its agent and leave nothing else moved.

**Every tick reads each service root once, on purpose.** A root can die or be
adopted by launchd without a socket moving: an ending agent session kills the
shell, a `pnpm` exits and leaves its `node`. `anyRootMoved` costs one
`proc_pidinfo` per root and forces a rebuild when a root is gone, recycled or
reparented. `buildTree` likewise drops a cached snapshot whose parent moved.

**Signals go to the logical root, never to a process group.** A dev server
started from a terminal shares its group with the user's shell. `SIGKILL` only
happens when the user explicitly asks for Force Stop.

**Command matching is word-boundary aware.** Use `String.containsToken`, not
`contains`. A plain substring search labels `ngrok` as Angular via `/bin/ng`.

**`containsToken` cannot match inside a versioned filename.** Digits and `-` are
word characters, so it fails on `spring-boot-3.2.0.jar`, `net8.0` and `php8.3`.
Evidence living in one of those needs a raw `contains` behind a runtime gate from
`DetectionContextRuntimes.swift` (`isJVM`, `isPHP`, `isDotNetBuildOutput`).

**No comments that restate the code.** The existing comments explain *why* a
non-obvious choice was made, usually with the concrete bug that forced it. Match
that bar or write nothing.

## Adding a service detector

Three edits, no new code paths:

1. A case in `ServiceType` with its display name, category and default ports.
   Set `specificity` by hand: the `default: 3` arm is for frameworks, generic
   runtimes belong at 1 and application servers at 2.
2. A `RuleBasedDetector` row in the matching file under
   `Sources/PortfoxKit/Detection/Detectors/` (`NodeDetectors`, `PythonDetectors`,
   `JVMDetectors`, `DotNetDetectors`, `RubyDetectors`, `PHPDetectors`,
   `GoRustDetectors`, `DatabaseDetectors`, `InfrastructureDetectors`).
3. An entry in `Tools/fetch-icons.py`, in `ICONS` or in `NO_BRAND_ICON` with a
   reason, then `python3 Tools/fetch-icons.py`.

Then a test in the matching `Tests/PortfoxKitTests/Detection/` file.
`CatalogueGuardTests` fails the build if you skip step 1's specificity, step 2
entirely, or step 3.

Every detector needs at least one match in its `requiredGroup` (default
`command`). Project evidence alone must never identify a service. A `custom`
signal carrying command-line evidence must pass `group: "command"` explicitly,
or it does not satisfy the gate.

`defaultPorts` is ordered by usefulness, not numerically. The first bound
default wins the port pill.

**A veto only disqualifies the detector that declares it.** Shared suppression,
such as `DetectionContext.isJVMTooling`, has to be repeated on every row in the
family, or a Surefire fork whose classpath mentions Spring gets reported as a
running application.

**Detection promotes.** `ListenerClassifier` consults the detection result
before its `/usr/bin/` and `.app/Contents/` noise rules, so a new generic runtime
detector drags every matching system process out of hiding. Those rows need
explicit vetoes, not optimism. The ephemeral-port rule is what actually saves
you: anything bound only above 49152 is system noise.

**The one exception is an orphan.** `Lineage.isOrphaned` holds when the logical
root's parent is launchd *and* the root's process group leader is gone. launchd
`setsid`s every job, so a GUI app or LaunchAgent leads its own group (all 923
ppid 1 jobs measured did), while a `workerd` whose `wrangler` died sits in a group
whose leader no longer exists. On top of that, the root's executable must not be
in a bundle or a system directory, and its cwd or executable directory must
resolve to a real project outside Homebrew, MacPorts, Nix, `/Library`,
`~/Library`, `/usr` and hidden folders under home. Databases, daemons and agent
tools never qualify. `hostService` passes an orphan no ports, so it skips the
ephemeral rule, and its primary port is the lowest it binds. `canRestart` is
false for it, because its argv is a dead launcher's child. Do not drop the group
check: it is what separates an orphan from a LaunchAgent in a project folder.

## Arrivals

`ScanResult.appeared(since:)` is the one diff, computed at the only moment both
scans exist as values, and it feeds both the notification and the row flash.

**It diffs `everyService`, not `services`.** `hidden` holds the system noise while
"Show all listeners" is off, so diffing the visible list turns one flip of that
preference into thirty arrivals.

**It is an id diff, not a value diff.** A manual Refresh drops every cache and can
re-resolve a version, so two results compare unequal while nothing started. That
same path can also move `primarySocket` and so change an id, which is why
`.userRequested` is never announced at all.

**`busyServiceIDs` cannot suppress a restart.** It is cleared when `restart`
returns, and a relaunched server has not bound its port by then. `ServiceArrivals`
records the expected port with a deadline instead, before anything is signalled.

**The flash never inserts a row, it is a property an existing row reads.** That is
how "no lingering closed rows" falls out, and why `recentIDs` is not intersected
with the live set the way `stubbornServiceIDs` is.

## Watched services

`ScanResult.departed(since:watching:)` is the mirror of `appeared`, but keyed by
`ServiceKey`, not by id. A restart under a new pid is the same server, so it must
not read as a stop.

**Every signal goes through `markStopping`.** It is what excuses the stop Portfox
caused, so the user never gets a "stopped" banner for their own Stop. A new stop
path that skips it fires that banner.

**Start Again needs the dead process's argv**, so `ServiceNotifier` keeps the last
departed `RunningService` per key in memory. A relaunch shares
`AppStateRestart.launch` with Restart.

**A watched service that is running drops the hidden refresh interval from 60s
to 10s.** A banner a minute late is useless. Nothing watched, or nothing watched
running, keeps 60s.

## Agent leftovers

`ServiceRepository.leftovers()` lists processes a coding agent left running that
hold no port, behind "Show agent leftovers" (off by default).

**It runs every tick, outside `refresh`.** A leftover appears without a socket
moving, which is exactly when `refresh` returns early. The cost is one sysctl:
only processes that launchd adopted after their group leader exited get a libproc
read, five on a measured machine, cached by identity like every detailed process.

**A leftover needs an agent marker in its own environment.** Being orphaned is not
enough, or every crash reporter and helper would be listed. An agent's own binary,
an interactive shell, an app bundle and a system binary never qualify. A `sh -c`
wrapper does, because it is the root of the leftover beneath it. Anything with a
pid that listens is a service and is left out, and Stop checks that again with a
fresh `lsof` and a fresh tree, since the scan's may be older than the leftover.

**Its memory lives in `LeftoverStore.memoryByID`, not in `LeftoverProcess`,** for
the same reason `ProcessMetrics` stays out of `ScanResult`.

**Codex kills a command's background children when the command ends,** so a
Codex leftover appears only when something daemonized itself. Claude Code's do not
die, which is what the measured example was.

## Warnings and badges

**A duplicate is the same `ServiceType` in the same service directory under a
different root.** The oldest root is the original, an unknown start time sorts
last. Two monorepo packages are never duplicates, and only `developmentService`
rows qualify. `duplicateOriginalPorts` is read off `rawResult`, so ignoring the
original leaves the copy marked.

**Memory and idle warnings never prompt.** Both are on by default and post only
once `notifier.isAuthorized`. Only switching one on asks macOS, the same as
watching a service. They measure dev servers with a host process
(`hostedDevServers`), workers included, never databases.

**Idle time is suspending-clock time.** `IdleWatch` adds the elapsed time the
caller measured, never wall dates, so a Mac that slept overnight does not wake to
a banner per server. Busy means at least 1% CPU or a remote port not open at the
previous sample. A held-open HMR socket is not activity. `IdleAlerts` keeps its own
previous sample, because `ProcessMetrics` keeps CPU only while the CPU column is
on, and filling it would draw that column with the preference off.

**Idle labels need no permission, banners do.** `isWatchingIdle` is the
preference alone, so a row shows "Idle 45m" past half the limit even before
macOS allows banners. Only posting checks `notifier.isAuthorized`.

**"Left behind" is what the badges already say.** `LeftBehindBanner` offers one
Stop for every row marked Orphaned, Ended or Duplicate, read off `result` so an
ignored server is never stopped from it. It arms like Stop All and goes through
`stopEach`, so `markStopping` excuses every stop it causes.

**Nothing is ever stopped by a warning.** The idle banner carries a Stop button,
and the stop goes through `stop(identifiedBy:)`, keyed by the warned root's pid and
start time, never a `ServiceKey`, so an old banner cannot stop the server that
replaced it. It reaches `markStopping` like every
other path.

**A linked worktree is a project boundary.** `ProjectResolver` truncates the
ancestor walk at the nearest `.git` that is a file pointing into
`.git/worktrees/`. A `.git` file pointing into `.git/modules/` is a submodule and
is walked through. Worktrees are never folded as siblings: `.claude/worktrees` is
a folder of checkouts, not a project.

**Localfox is recognised by `LOCALFOX_HOST`,** read from the same `KERN_PROCARGS2`
buffer as argv, and only when it is a `.localhost` host. `browserURL` uses it.
`localURL` never does, because the HTTP probe must stay on loopback. macOS withholds
a platform binary's environment, so `/usr/bin/python3` never shows as Localfox.

## Localization

The app ships in English, Czech, German, Spanish and French and follows the system
language. `App/Portfox/Resources/Localizable.xcstrings` holds every string, the kit's
included. After a UI string changes, run `make strings` and translate the new keys in
all four languages. `LocalizationGuardTests` fails on a missing one, a lost placeholder
or a missing plural form.

**Kit strings use `String(localized:)` with no bundle.** It resolves against
`Bundle.main`, which is the app. The CLI in `Contents/Helpers` and `portfox-scan` have
no catalog there, so their output stays English. Never use `Bundle.module`.

**A plain `String` parameter is not extracted.** Make it `LocalizedStringKey`, or wrap
the literal. Never build a sentence from fragments, and never use a localized string as
an identifier. Pass ports as `String(port)`, or a locale groups the digits.

**Address and terms:** Czech vy, German du, Spanish tú, French vous. Buttons are
infinitives. Reuse the wording already in the catalog and keep Localfox's the same.
Check a layout with `--snapshot out.png --demo -AppleLanguages "(de)"`.

## Appearance

`Theme` uses semantic system colours for controls, text and surfaces, with
custom tints for status and process roles. Leave `AccentColor.colorset` empty
so the app follows the system accent.

The sidebar uses the unemphasized system selection. Reserve the solid accent
for the selected service. The dashboard remembers the inspector toggle in
`dashboard.showsInspector`. Pass `-dashboard.showsInspector NO` to capture
the table on its own.

Preferences snapshots use an offscreen `NSHostingView` for native controls.
Pass `--snapshot-prefs out.png --preferences-category appearance` to capture a tab.

**A dynamic `NSColor` resolves under `ImageRenderer` too**, against the
environment's `colorScheme`, and `.opacity()` on one stays dynamic. Both were
measured, not assumed. This is why the palette is not a global the views read:
a global cannot be observed, and faking the invalidation with `.id(scheme)`
destroys the `@State` of every surface it wraps.

**Every surface root wears `themedSurface(state.appearance.colorScheme)`.**
`preferredColorScheme` is a scene preference and no-ops under `ImageRenderer`.
Sheets and popovers presented from a themed root inherit it, so they need
nothing; a surface `ImageRenderer` hosts directly does need its own.

**`Appearance` is the only writer.** It sets `NSApp.appearance` as well as the
environment, because the service logos are asset appearance variants and
`NSImage(named:)` resolves those against `NSApp.effectiveAppearance`.
`setAppearance:` re-enters through its own `effectiveAppearance` observer before
the property reads back, so `apply()` carries a reentrancy flag. Without it the
process recurses until the stack runs out.

**`NSApp` is nil while the scene builds its state**, so the AppKit half waits on
`didFinishLaunching`. The snapshot entry points build a second `AppState` from
inside that callback, where the notification has already fired, which is why
`Appearance.init` carries both branches.

**A row never draws its own card.** Rows sit flat on `background` and `RowList`
draws the hairline between neighbours, never above the first. Hover, selection and
the arrival wash are a `rowRadius` fill inside the row, so none of them can change
its height. `card` is for contained elements only: fact tables, the process tree,
preference groups. Group and section titles go through `groupLabelStyle()`.

**Compact rows fall back per row, never by dropping content.** With "Compact rows"
on, a row tries one line inside `ViewThatFits` and takes two when that line does
not fit at its ideal width. The one-line variant is `fixedSize` horizontally,
because squeezed it truncated a service name rather than falling back. A badge is
never dropped for room: an origin or container badge is a warning.

**An agent badge is the bare mark, never a wash behind it.** A tinted fill under
a brand colour halved its contrast. The marks are LobeHub's, pinned in
`fetch-icons.py`, because simple-icons has no OpenAI, Antigravity or Grok mark.
Claude, Codex, Gemini and Antigravity keep their brand colours; the rest are
templates in the text colour. Antigravity ships as PNGs, because its mark is
blurred blobs and CoreSVG ignores filters, so the script needs `rsvg-convert`.
An ended session is the mark plus a warning-tinted "Ended" word. "Agent badges:
Name" brings back the words, and Orphaned is a word in both styles. A new
`AgentKind` fails `CatalogueGuardTests` until it has a mark. The version beside
the folder gives way only to a badge with words in it.

Use `onAccent` on solid selections and `accentText` for accent glyphs.

## Snapshots

`ImageRenderer` lays out in one pass and never draws scroll content, so every
scrollable surface carries a `scrolls` escape hatch that the snapshot path turns
off. A `TextField` renders as an empty placeholder block, which is why the
dashboard's search box draws flat text under a snapshot.

The logos are asset appearance variants, and `ImageRenderer` rasterises them
against the drawing appearance, which is the Mac's own. `SnapshotRenderer` renders
inside `performAsCurrentDrawingAppearance`, or a light snapshot on a dark Mac
draws Bun's white mark on white.

`--demo` renders `SnapshotFixture` instead of scanning, and skips announcing the
surface, because that starts a scan which would replace the fixture. The README
images in `docs/images/` are copied from `snapshots/popover-demo*.png`.

The popover measures its own list height. Inside an `NSPopover` a
`ScrollView` has no intrinsic height and collapses to nothing.

## Releases

**Pass a closure, never a `@MainActor` method reference, where SwiftUI wants a
`@Sendable` one.** `Binding(set: state.setShowsLeftovers)` builds locally on Xcode
27 but crashes Swift 6.3's optimizer on the CI's Xcode 26 while it emits a
reabstraction thunk, so the release archive fails while CI stays green.
`set: { state.setShowsLeftovers($0) }` compiles everywhere.

Push a `vMAJOR.MINOR.PATCH` tag. `.github/workflows/release.yml` archives,
signs with Developer ID, notarizes, staples, builds the DMG and publishes it.
`CHANGELOG.md` must have a `## [X.Y.Z]` section first: it is the GitHub release
body and the Sparkle release notes, and the job fails in its first minute without
it.

The release carries three assets: `Portfox-X.Y.Z.dmg`, a version-less
`Portfox.dmg` that the site's `/download` redirect serves, and a one-item
`appcast.xml` that `portfox.kandera.cz/appcast.xml` redirects to. Both go through
`releases/latest/download/`, so a release never needs a site deploy. Appcast
enclosures always use the versioned URL.

A second `tap` job then sets `version` and `sha256` in `Casks/portfox.rb` of
`xergic/homebrew-tap` and pushes. It runs on its own runner with the
`HOMEBREW_TAP_TOKEN` secret, a fine-grained PAT with contents write on the tap
only, so that token never shares a machine with the signing identity.

`MARKETING_VERSION` comes from the tag and `CURRENT_PROJECT_VERSION` from the
run number, so `project.yml` stays at its placeholder and nobody edits a version
by hand.

**The app is arm64 only.** `ARCHS: arm64` in `project.yml`. macOS 26 is the last
release for the few Intel Macs it supports, so a second slice buys almost nobody.

**A release build must archive, never build.** `xcodebuild build` resolves the
destination to the runner's own arch. Only `archive -destination
'generic/platform=macOS'` lets `ARCHS` decide, which is why the workflow fails the
job when the binary is anything but arm64.

**Both the app and the DMG get notarized and stapled.** A ticket stapled to the
DMG alone leaves the copied app waiting on an online check at first launch.

### A local build to hand to someone

`make archive` (or `Tools/archive.sh 0.2.0`) runs the same archive invocation
without a Developer ID, and writes `dist/Portfox.app` and `dist/Portfox-<v>.dmg`.
It fails the run when the binary is anything but arm64, exactly as CI does.

Version defaults to the latest git tag, build number to `git rev-list --count
HEAD`. Locally there is no run number to borrow, and the commit count is the
cheapest value that only ever goes up, which is what `CFBundleVersion` needs.

The script skips `-exportArchive` and copies the app out of the archive instead.
Export wants a team and an export plist, and `project.yml` signs ad hoc.

The result is not notarized, so macOS 15 blocks it and offers no right-click
Open. The recipient runs `xattr -dr com.apple.quarantine`. Tag a release when
that is not acceptable.

## Git

Conventional Commits, single short sentence, no body, no co-author trailer.
Work on `main` unless the change is large enough to want review in isolation.
