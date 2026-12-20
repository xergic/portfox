import Foundation

/// A coding agent that can sit above a dev server it started.
public enum AgentKind: String, Sendable, Hashable, Codable, CaseIterable {
    case claudeCode
    case codex
    case antigravity
    case openCode
    case geminiCLI
    case cursor
    case grokBuild

    public var displayName: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        case .openCode: "OpenCode"
        case .geminiCLI: "Gemini CLI"
        case .cursor: "Cursor"
        case .grokBuild: "Grok Build"
        }
    }

    /// The badge mark in the app's asset catalogue, written by `Tools/fetch-icons.py`.
    public var iconAssetName: String { "agent-\(rawValue)" }

    /// Exact basenames, so `claude-mem`, `codex-code-mode-host` and a
    /// `claude-code@latest` directory never match. Case-sensitive on purpose:
    /// the desktop app's binary is `Claude`, and it is not the CLI. The IDE
    /// apps are absent on purpose too: a server typed into Cursor's terminal by
    /// hand has `Cursor` above it exactly as an agent's does, so the IDE agents
    /// are known only by their environment markers.
    private static let byName: [String: AgentKind] = [
        "claude": .claudeCode, "codex": .codex, "agy": .antigravity,
        "opencode": .openCode, "grok": .grokBuild, "cursor-agent": .cursor,
    ]

    /// Agents that ship as a script, so the process is `node` and only argv[1] names them.
    private static let byScript: [String: AgentKind] = ["gemini": .geminiCLI]

    /// The kernel's process names that mean a session of this agent may still
    /// run. Nil when no name can tell: Gemini CLI runs as `node`.
    var processNames: Set<String>? {
        switch self {
        case .claudeCode: ["claude"]
        case .codex: ["codex"]
        case .antigravity: ["agy", "Antigravity"]
        case .openCode: ["opencode"]
        case .geminiCLI: nil
        case .cursor: ["cursor-agent", "Cursor"]
        case .grokBuild: ["grok"]
        }
    }

    static func of(_ process: ProcessSnapshot) -> AgentKind? {
        if let kind = byName[process.executableName]
            ?? process.arguments.first.flatMap({ byName[($0 as NSString).lastPathComponent] }) {
            return kind
        }
        // Only under a JavaScript runtime, so `python3 ./gemini` in some repo is not the agent.
        guard ["node", "bun"].contains(process.executableName), process.arguments.count > 1 else { return nil }
        return byScript[(process.arguments[1] as NSString).lastPathComponent]
    }
}

/// Who started a service, when that is worth telling the user.
public enum ServiceOrigin: Sendable, Hashable {
    /// The launcher died and launchd adopted the service, so nothing will ever
    /// stop it on its own.
    case orphaned
    case agent(AgentKind)
    /// The agent's session is gone and its server is still running.
    case agentEnded(AgentKind)

    /// Sentence case, the text of the row badge.
    public var label: String {
        switch self {
        case .orphaned:
            String(localized: "Orphaned", comment: "Origin badge when a service's parent launcher exited")
        case .agent(let agent):
            agent.displayName
        case .agentEnded(let agent):
            String(
                localized: "\(agent.displayName) · ended",
                comment: "Origin badge when a coding agent's session ended; placeholder is the agent name such as Claude Code"
            )
        }
    }

    /// The agent named, live or ended. Nil for Orphaned.
    public var agent: AgentKind? {
        switch self {
        case .orphaned: nil
        case .agent(let agent), .agentEnded(let agent): agent
        }
    }

    /// Nothing that started it is left to stop it.
    public var isAbandoned: Bool {
        switch self {
        case .orphaned, .agentEnded: true
        case .agent: false
        }
    }
}

/// The agent process seen above a server while both ran. Remembered by the
/// agent's pid and start time, so once the agent exits the server can be called
/// ended exactly, for agents that leave no pid in the environment, and for a
/// platform binary such as `/usr/bin/python3`, whose environment macOS withholds.
struct AgentLauncher: Sendable {
    let kind: AgentKind
    let process: ProcessSnapshot

    func isAlive(in tree: ProcessTree) -> Bool {
        tree.process(process.pid)?.identity == process.identity
    }
}

/// Where a service came from: the agent that launched it, or the fact that
/// whatever launched it is gone.
public enum Lineage {
    /// Deep enough for `claude → zsh → pnpm → sh -c → node → node`, shallow
    /// enough that a terminal several sessions up is never reached by accident.
    public static let ancestorDepth = 12

    /// Who started a service. An ended session outranks Orphaned, since it
    /// names what died. `launcher` is the agent seen above the server, on this
    /// scan or an earlier one, checked by pid and start time, so it answers
    /// exactly where a marker can only guess. `liveness` answers for the
    /// marker's session: alive, gone, or nil when it cannot be told.
    public static func origin(
        isOrphaned: Bool,
        isUserManaged: Bool,
        launcher: (kind: AgentKind, alive: Bool)?,
        marker: AgentSessionMarker?,
        liveness: (AgentSessionMarker) -> Bool?
    ) -> ServiceOrigin? {
        guard isOrphaned || isUserManaged else { return nil }
        if let launcher, !launcher.alive { return .agentEnded(launcher.kind) }
        let session = marker.map { ($0, liveness($0)) }
        if let live = launcher?.kind ?? session.flatMap({ $0.1 == true ? $0.0.kind : nil }) {
            return isOrphaned ? .orphaned : .agent(live)
        }
        if let (marker, alive) = session, alive == false { return .agentEnded(marker.kind) }
        return isOrphaned ? .orphaned : nil
    }

    /// Whether a marker's agent still runs, checked beyond the ancestors because
    /// a daemonized server has left the agent's tree while the session runs.
    /// Claude Code's recorded pid answers exactly. The others record none, so a
    /// session is gone only when no process of that agent runs at all, and
    /// unknown otherwise. OpenCode keeps a server running between sessions,
    /// which makes it unknown for as long as that server lives.
    public static func liveness(
        of marker: AgentSessionMarker,
        tree: ProcessTree,
        runningNames: () -> Set<String>
    ) -> Bool? {
        if let pid = marker.agentPID { return tree.process(pid).flatMap(AgentKind.of) == marker.kind }
        guard let names = marker.kind.processNames else { return nil }
        return names.isDisjoint(with: runningNames()) ? false : nil
    }

    /// The nearest agent among a listener's ancestors, nearest first.
    ///
    /// Plain ancestors rather than `logicalRoot`, because an agent runs every
    /// command through a shell, and the shell is a boundary that the logical
    /// root walk refuses to cross.
    public static func agent(among ancestors: [ProcessSnapshot]) -> AgentKind? {
        ancestors.lazy.compactMap(AgentKind.of).first
    }

    /// The nearest agent process among the ancestors, for `AgentLauncher`.
    static func agentProcess(among ancestors: [ProcessSnapshot]) -> (kind: AgentKind, process: ProcessSnapshot)? {
        ancestors.lazy.compactMap { process in AgentKind.of(process).map { ($0, process) } }.first
    }

    /// Whether launchd adopted the service's root because its launcher died, and
    /// the root belongs to one of the user's projects. The root is the process
    /// launchd adopted, so its executable is the one the location rules judge.
    ///
    /// Plenty of processes have launchd as their parent on purpose: GUI apps,
    /// LaunchAgents, Homebrew services. launchd `setsid`s every job it starts,
    /// so each of those leads its own process group. A process whose group
    /// leader has exited was started by something that is gone. The project
    /// requirement and the location exclusions then keep out anything that is
    /// not the user's own code.
    public static func isOrphaned(
        root: ProcessSnapshot,
        category: ServiceCategory,
        tree: ProcessTree,
        cwdProject: ProjectSnapshot?,
        executableProject: @autoclosure () -> ProjectSnapshot?
    ) -> Bool {
        guard isAdoptedFromDeadLauncher(root, tree: tree),
              category != .database, category != .infrastructure, category != .agent,
              let executable = root.resolvedExecutablePath,
              !isPackagedExecutable(executable)
        else { return false }

        return isUserProject(cwdProject) || isUserProject(executableProject())
    }

    /// launchd adopted it and its group leader is gone, so whatever started it
    /// has exited. Needs only the skeleton, which is why leftovers test it first.
    static func isAdoptedFromDeadLauncher(_ process: ProcessSnapshot, tree: ProcessTree) -> Bool {
        guard process.parentPID == 1, let group = process.processGroupID else { return false }
        return group != process.pid && tree.process(group) == nil
    }

    private static func isUserProject(_ project: ProjectSnapshot?) -> Bool {
        guard let project, project.rootKind != .directory else { return false }
        return !isPackagedLocation(project.root.path)
    }

    /// `/usr/local/bin/node` is where the nodejs.org installer puts Node, and a
    /// Homebrew Node is just as much the user's runtime, so neither is excluded
    /// here. A Homebrew daemon is caught by `isPackagedLocation` instead, since
    /// its working directory resolves to the Homebrew prefix's own git repository.
    static func isPackagedExecutable(_ path: String) -> Bool {
        let path = path.lowercased()
        if SystemPaths.isInsideAppBundle(path) || SystemPaths.isShippedWithSystem(path) { return true }
        if path.hasPrefix("/usr/local/") { return false }
        return path.hasPrefix("/library/") || path.hasPrefix("/usr/")
    }

    /// Package managers whose prefix is somebody else's install. asdf and mise
    /// are left out: they hold the user's runtimes, never a project root.
    private static let packageManagerMarkers = RunningService.installationSources
        .filter { ["Homebrew", "MacPorts", "Nix"].contains($0.name) }
        .map(\.marker)

    /// Project roots that are somebody else's install rather than the user's code.
    static func isPackagedLocation(_ path: String) -> Bool {
        let lowered = path.lowercased()
        let path = lowered.hasSuffix("/") ? lowered : lowered + "/"
        if path.contains(".app/") { return true }
        if ["/system/", "/library/", "/usr/", "\(SystemPaths.home)/library/"].contains(where: path.hasPrefix) {
            return true
        }
        if packageManagerMarkers.contains(where: path.contains) { return true }

        // `~/.vscode/extensions`, `~/.cursor`, `~/.claude/plugins`: tool installs,
        // each with a manifest, none of them a project the user is working on.
        guard path.hasPrefix(SystemPaths.home + "/") else { return false }
        return path.dropFirst(SystemPaths.home.count).contains("/.")
    }
}
