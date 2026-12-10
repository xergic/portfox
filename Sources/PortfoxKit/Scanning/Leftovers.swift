import Foundation

/// A process a coding agent started that holds no port and that nothing waits
/// on any more: a `vitest --watch`, a `tsc -w`, an MCP server whose session
/// crashed. Anything listening is a service and never appears here.
///
/// Like `ScanResult`, it holds nothing that moves while the process runs, so two
/// reads of an unchanged machine compare equal and nothing redraws.
public struct LeftoverProcess: Identifiable, Hashable, Sendable {
    public var id: String { root.identity }
    public let root: ProcessSnapshot
    public let agent: AgentKind
    /// The agent's session is known to be gone. False while it runs, and when
    /// that cannot be told, the same as `ServiceOrigin.agentEnded`.
    public let sessionEnded: Bool
    /// `.unknown` when no detector recognises the command.
    public let type: ServiceType
    public let project: ProjectSnapshot?
    /// The root and everything under it, which is what its memory is.
    public let pids: [pid_t]

    public init(
        root: ProcessSnapshot,
        agent: AgentKind,
        sessionEnded: Bool,
        type: ServiceType,
        project: ProjectSnapshot?,
        pids: [pid_t]
    ) {
        self.root = root
        self.agent = agent
        self.sessionEnded = sessionEnded
        self.type = type
        self.project = project
        self.pids = pids
    }

    /// A framework's name when a detector knows one, and otherwise the command.
    /// A generic runtime says less than its script: every stray watcher is
    /// "Node.js", while `vitest` says which one to stop.
    public var displayName: String {
        type.specificity > 1 ? type.displayName : Self.commandName(of: root)
    }

    private static let runtimes: Set<String> = ["node", "bun", "deno", "ruby", "php", "java", "npx", "tsx"]

    /// The script a runtime runs rather than the runtime, so a stray
    /// `node …/.bin/vitest --watch` reads as `vitest`, not as one more `node`.
    static func commandName(of process: ProcessSnapshot) -> String {
        let executable = process.executableName
        let isRuntime = runtimes.contains(executable.lowercased()) || executable.lowercased().hasPrefix("python")
        guard isRuntime else { return executable }
        let arguments = process.arguments.dropFirst()
        if let flag = arguments.firstIndex(of: "-m"), arguments.indices.contains(flag + 1) {
            return arguments[flag + 1]
        }
        // Inline source is no name at all.
        if arguments.contains(where: ["-e", "--eval", "-c", "-p", "--print"].contains) { return executable }
        guard let script = arguments.first(where: { !$0.hasPrefix("-") }) else { return executable }
        let name = (script as NSString).lastPathComponent
        let stem = (name as NSString).deletingPathExtension
        return stem.isEmpty ? name : stem
    }
}

/// Finds leftovers in two passes, so the expensive reads happen only for the
/// handful of processes that pass the cheap one.
public enum Leftovers {
    /// launchd adopted it and its group leader is gone, so whatever started it
    /// has exited. The same test `Lineage.isOrphaned` opens with, on the
    /// skeleton alone. On a measured machine five processes passed it.
    static func isCandidate(_ process: ProcessSnapshot, tree: ProcessTree, uid: uid_t) -> Bool {
        guard process.parentPID == 1, process.uid == uid, let group = process.processGroupID else { return false }
        return group != process.pid && tree.process(group) == nil
    }

    /// The marker that makes a candidate an agent's leftover, or nil. An
    /// agent's own process, a shell, an app bundle and a system binary never
    /// qualify: the last two are crash reporters and helpers, and macOS
    /// withholds a system binary's environment anyway.
    static func marker(of process: ProcessSnapshot) -> AgentSessionMarker? {
        guard let marker = process.agentSession,
              AgentKind.of(process) == nil,
              ProcessRole.of(process) != .boundary,
              let executable = process.resolvedExecutablePath,
              !Lineage.isPackagedExecutable(executable)
        else { return nil }
        return marker
    }

    /// Ended sessions first, since those are the ones nothing will ever stop.
    static func sorted(_ leftovers: [LeftoverProcess]) -> [LeftoverProcess] {
        leftovers.sorted { lhs, rhs in
            if lhs.sessionEnded != rhs.sessionEnded { return lhs.sessionEnded }
            return (lhs.root.startTime ?? .distantPast) > (rhs.root.startTime ?? .distantPast)
        }
    }
}
