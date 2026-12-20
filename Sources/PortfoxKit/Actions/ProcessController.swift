import Darwin
import Foundation

/// Stops services.
///
/// Two rules govern everything here.
///
/// Signals go to a single pid, never to a process group. A dev server started
/// from a terminal shares its group with the user's shell, so `killpg` would
/// take the shell down with it.
///
/// Every signal is preceded by a fresh identity read. A snapshot taken during a
/// scan can be seconds old, and in that window the kernel can hand the same pid
/// to an entirely different process. `kill(pid, 0)` proves only that a pid is
/// occupied, so occupancy is never treated as proof of identity.
public struct ProcessController: Sendable {
    public enum Outcome: Equatable, Sendable {
        /// The process is gone, and so is everything it started.
        case exited
        /// The process is gone but some of its children ignored SIGTERM and have
        /// reparented to launchd. Their pids are reported so the user can deal
        /// with them, since the service row itself is about to disappear.
        case exitedLeavingChildren(pids: [pid_t])
        /// The signal was delivered but the process is still alive. Offer Force Stop.
        case stillRunning
        /// Owned by another user, or otherwise not ours to signal.
        case notPermitted
        /// Already gone, or the pid now hosts a different process.
        case notFound
        /// Refused by Portfox itself because signalling it would be unsafe.
        case refused(reason: String)

        /// Whether the port is now free, which is the only question a restart asks.
        /// `notFound` counts: the process was already gone before the signal.
        public var didStop: Bool {
            switch self {
            case .exited, .exitedLeavingChildren, .notFound: true
            case .stillRunning, .notPermitted, .refused: false
            }
        }
    }

    private let inspector: ProcessInspector
    private let gracePeriod: Duration
    private let pollInterval: Duration

    public init(
        inspector: ProcessInspector = ProcessInspector(),
        gracePeriod: Duration = .seconds(3),
        pollInterval: Duration = .milliseconds(150)
    ) {
        self.inspector = inspector
        self.gracePeriod = gracePeriod
        self.pollInterval = pollInterval
    }

    /// Sends SIGTERM to the service's logical root and waits up to the grace
    /// period for it to exit.
    ///
    /// The descendant list is captured before the signal, because children
    /// reparent to launchd the moment their parent dies and are then unreachable
    /// through the tree.
    public func stop(_ service: RunningService, tree: ProcessTree? = nil) async -> Outcome {
        guard let target = signalTarget(of: service) else { return Self.containerRefusal }
        return await terminate(target, tree: tree)
    }

    /// Targets only the inspected socket owner, without sweeping descendants.
    public func stopListener(_ service: RunningService) async -> Outcome {
        guard service.hasHostProcess else { return Self.containerRefusal }
        guard service.listenerProcess.startTime != nil else {
            return .refused(reason: "a listener with unknown process start time")
        }
        return await terminate(service.listenerProcess, tree: nil, requireUnchangedCommand: true)
    }

    /// The same SIGTERM, grace period and orphan sweep, aimed at a leftover's
    /// root. Leftovers are read on their own cadence, so the scan's tree may be
    /// older than the leftover, and a recycled pid in it would point the sweep
    /// at a stranger. The tree is read fresh, and a subtree that has started
    /// listening since is a service now and is refused.
    public func stop(_ leftover: LeftoverProcess, listeners: Set<pid_t>) async -> Outcome {
        let tree = ProcessTree(processes: inspector.processSkeleton())
        let subtree = [leftover.root.pid] + tree.descendants(of: leftover.root.pid).map(\.pid)
        if subtree.contains(where: listeners.contains) {
            return .refused(reason: String(
                localized: "process that now listens on a port",
                comment: "Noun phrase completing 'Portfox will not signal a <reason>.'"
            ))
        }
        return await terminate(leftover.root, tree: tree)
    }

    private func terminate(
        _ target: ProcessSnapshot, tree: ProcessTree?, requireUnchangedCommand: Bool = false
    ) async -> Outcome {
        let verdict = verify(target, requireUnchangedCommand: requireUnchangedCommand)
        guard verdict == .exited else { return verdict }

        let descendants = tree?.descendants(of: target.pid) ?? []
        guard kill(target.pid, SIGTERM) == 0 else { return outcomeForErrno() }

        guard await waitForExit(of: target) else { return .stillRunning }
        return Outcome.exitedLeavingChildren(pids: await sweepOrphans(descendants)).normalised
    }

    /// Sends SIGKILL to the logical root and to any descendant that outlives it.
    /// Only offered after a SIGTERM has already failed.
    public func forceStop(_ service: RunningService, tree: ProcessTree) async -> Outcome {
        guard let target = signalTarget(of: service) else { return Self.containerRefusal }
        let verdict = verify(target)
        guard verdict == .exited else { return verdict }

        let descendants = tree.descendants(of: target.pid)
        let rootSignalled = kill(target.pid, SIGKILL) == 0
        try? await Task.sleep(for: pollInterval)

        // A failure to signal the root is not a reason to leave its orphaned
        // children behind, so the descendant sweep runs either way.
        for child in descendants where verify(child) == .exited {
            _ = kill(child.pid, SIGKILL)
        }

        try? await Task.sleep(for: pollInterval)
        if inspector.isSameProcessAlive(target) { return rootSignalled ? .stillRunning : .notPermitted }
        return .exited
    }

    // MARK: - Safety

    static var containerRefusal: Outcome {
        .refused(reason: String(
            localized: "a container's shared port forwarder",
            comment: "Noun phrase completing 'Portfox will not signal a <reason>.'"
        ))
    }

    /// The process to signal, or nil when there is none that may be signalled.
    ///
    /// A container row points `rootProcess` at the forwarder that publishes every
    /// container's port, so signalling it takes the whole machine's containers
    /// offline. `safetyCheck` cannot catch this: it is handed a `ProcessSnapshot`
    /// and the forwarder looks like any other user process. The check has to sit
    /// here, in the two entry points that can still see the `RunningService`, and
    /// it lives in the kit so `portfox-scan --stop` is refused too.
    private func signalTarget(of service: RunningService) -> ProcessSnapshot? {
        service.hasHostProcess ? service.rootProcess : nil
    }

    /// Confirms the pid still hosts the process the snapshot describes, then
    /// applies the safety rules to the freshly read process rather than the
    /// stale one. Returns `.exited` when it is safe to signal.
    func verify(_ snapshot: ProcessSnapshot, requireUnchangedCommand: Bool = false) -> Outcome {
        guard let current = inspector.snapshot(pid: snapshot.pid) else { return .notFound }
        guard current.identity == snapshot.identity else { return .notFound }
        if requireUnchangedCommand {
            guard snapshot.executablePath != nil,
                  current.executablePath == snapshot.executablePath,
                  current.arguments == snapshot.arguments,
                  current.workingDirectory == snapshot.workingDirectory else {
                return .refused(reason: "a listener whose command or working directory could not be verified")
            }
        }
        return safetyCheck(current)
    }

    /// Everything Portfox refuses to signal. Returns `.exited` when the process
    /// is safe to signal, which reads oddly but keeps the call sites to a single
    /// comparison.
    func safetyCheck(_ process: ProcessSnapshot) -> Outcome {
        guard process.pid > 1 else {
            return .refused(reason: String(
                localized: "system process",
                comment: "Noun phrase completing 'Portfox will not signal a <reason>.'"
            ))
        }
        guard process.pid != getpid() else {
            return .refused(reason: String(
                localized: "Portfox itself",
                comment: "Noun phrase completing 'Portfox will not signal a <reason>.'"
            ))
        }
        guard process.uid == getuid() else { return .notPermitted }
        guard ProcessRole.of(process) != .boundary else {
            return .refused(reason: String(
                localized: "shell or terminal session",
                comment: "Noun phrase completing 'Portfox will not signal a <reason>.'"
            ))
        }
        return .exited
    }

    // MARK: - Waiting

    private func waitForExit(of target: ProcessSnapshot) async -> Bool {
        let deadline = ContinuousClock.now + gracePeriod
        while ContinuousClock.now < deadline {
            try? await Task.sleep(for: pollInterval)
            if !inspector.isSameProcessAlive(target) { return true }
        }
        return !inspector.isSameProcessAlive(target)
    }

    /// Children that outlive their parent get the same SIGTERM the user asked
    /// for. Anything that survives that is escalated by the user, never here.
    private func sweepOrphans(_ descendants: [ProcessSnapshot]) async -> [pid_t] {
        // Verified and signalled in the same step, one process at a time.
        // Verifying the whole list first and signalling it afterwards would leave
        // a window in which the kernel recycles a pid between the two, which is
        // the exact failure the identity check exists to prevent.
        var signalled: [ProcessSnapshot] = []
        for orphan in descendants where verify(orphan) == .exited {
            guard kill(orphan.pid, SIGTERM) == 0 else { continue }
            signalled.append(orphan)
        }
        guard !signalled.isEmpty else { return [] }

        try? await Task.sleep(for: gracePeriod)
        return signalled.filter { inspector.isSameProcessAlive($0) }.map(\.pid)
    }

    private func outcomeForErrno() -> Outcome {
        switch errno {
        case EPERM: .notPermitted
        case ESRCH: .notFound
        default: .stillRunning
        }
    }
}

private extension ProcessController.Outcome {
    /// An empty orphan list is a plain exit.
    var normalised: ProcessController.Outcome {
        if case .exitedLeavingChildren(let pids) = self, pids.isEmpty { return .exited }
        return self
    }
}
