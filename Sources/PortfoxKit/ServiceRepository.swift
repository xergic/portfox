import Foundation

public struct ScanResult: Sendable, Equatable {
    /// Everything that survived filtering, best first.
    public let services: [RunningService]
    /// Project headings for services that belong to a project.
    public let groups: [ProjectGroup]
    /// Databases, daemons and anything without a project.
    public let standalone: [RunningService]
    /// Agent tooling such as plugin daemons. Never in a project group.
    public let agentTools: [RunningService]
    /// Every listener seen, including the ones filtered out.
    public let allSockets: [ListeningSocket]
    /// Services rejected by the filter. Shown when "Show all listeners" is on.
    public let hidden: [RunningService]

    public init(
        services: [RunningService],
        groups: [ProjectGroup],
        standalone: [RunningService],
        agentTools: [RunningService] = [],
        allSockets: [ListeningSocket],
        hidden: [RunningService]
    ) {
        self.services = services
        self.groups = groups
        self.standalone = standalone
        self.agentTools = agentTools
        self.allSockets = allSockets
        self.hidden = hidden
    }

    public static let empty = ScanResult(services: [], groups: [], standalone: [], agentTools: [], allSockets: [], hidden: [])
}

extension ScanResult {
    /// The same result narrowed to the services that pass `isIncluded`, with the
    /// project headings and the standalone list rebuilt so neither can reference
    /// a service that is no longer in `services`.
    ///
    /// `allSockets` and `hidden` carry through untouched. They describe the
    /// machine, not the view, which is why the sidebar footer keeps counting
    /// every listener the same way it already counts the filtered-out ones.
    ///
    /// Returns `self` when nothing was removed, without having allocated. The
    /// no-op is the common case, and it runs on every redraw of the sidebar.
    public func keeping(_ isIncluded: (RunningService) -> Bool) -> ScanResult {
        guard let firstDropped = services.firstIndex(where: { !isIncluded($0) }) else { return self }

        var kept = Array(services[..<firstDropped])
        kept.append(contentsOf: services[services.index(after: firstDropped)...].filter(isIncluded))

        let allowed = Set(kept.map(\.id))
        return ScanResult(
            services: kept,
            groups: groups
                .map { ProjectGroup(project: $0.project, services: $0.services.filter { allowed.contains($0.id) }) }
                .filter { !$0.services.isEmpty },
            standalone: standalone.filter { allowed.contains($0.id) },
            agentTools: agentTools.filter { allowed.contains($0.id) },
            allSockets: allSockets,
            hidden: hidden
        )
    }
}

extension ScanResult {
    /// Services that are in no group, not standalone and not an agent tool.
    /// The split should leave none, but showing one beats silently dropping a
    /// running server.
    public var ungrouped: [RunningService] {
        let placed = Set(
            groups.flatMap { $0.services.map(\.id) } + standalone.map(\.id) + agentTools.map(\.id)
        )
        return services.filter { !placed.contains($0.id) }
    }
}

extension ScanResult {
    /// Every listener the scan saw, whether or not the filter kept it.
    ///
    /// The union, not `services`, is what a diff has to run over. `hidden` holds
    /// the system noise while "Show all listeners" is off, so diffing the visible
    /// list alone would turn one flip of that preference into thirty arrivals.
    public var everyService: [RunningService] { services + hidden }

    /// Services here whose id was absent from `previous`.
    ///
    /// An id diff, not a value diff. A manual Refresh drops every cache and can
    /// re-resolve a version or a project name, so the results compare unequal
    /// while nothing actually started.
    public func appeared(since previous: ScanResult) -> [RunningService] {
        let known = Set(previous.everyService.map(\.id))
        return everyService.filter { !known.contains($0.id) }
    }
}

/// One turn of the scan loop.
///
/// `didRebuild` is false when the listening sockets had not moved since the last
/// call, so `result` and `tree` are the same values the caller already holds and
/// it has nothing to apply.
public struct ScanUpdate: Sendable {
    public let result: ScanResult
    public let tree: ProcessTree?
    public let didRebuild: Bool

    public init(result: ScanResult, tree: ProcessTree?, didRebuild: Bool) {
        self.result = result
        self.tree = tree
        self.didRebuild = didRebuild
    }
}

public struct ScanOptions: Sendable, Equatable {
    public var showAllListeners: Bool
    public var groupSiblingRepositories: Bool

    public init(showAllListeners: Bool = false, groupSiblingRepositories: Bool = true) {
        self.showAllListeners = showAllListeners
        self.groupSiblingRepositories = groupSiblingRepositories
    }

    public static let `default` = ScanOptions()
}

/// Owns the whole pipeline and its caches.
///
/// An actor because the app refreshes on a timer while the user can also refresh
/// by hand, and both paths share the project metadata cache.
public actor ServiceRepository {
    private let scanner: ListenerScanner
    private let inspector: ProcessInspector
    private let resolver: any ProjectResolving
    private let engine: DetectionEngine
    private let classifier: ListenerClassifier
    private let iconResolver: IconResolver
    private let lister: ContainerLister
    private let versionResolver = VersionResolver()

    /// Project metadata keyed by directory. Filesystem walks are the expensive
    /// part of a refresh, and project layout almost never changes between scans.
    private var projectCache: [String: (snapshot: ProjectSnapshot?, expires: ContinuousClock.Instant)] = [:]
    private let projectCacheTTL: Duration

    /// Process metadata keyed by pid and start time, so a recycled pid misses.
    private var processCache: [String: ProcessSnapshot] = [:]

    /// What the container daemon last reported. Read only on a rebuild that found
    /// a forwarder listening, so an idle machine never spawns `docker` at all.
    private var containerCache: (containers: [ContainerSnapshot], expires: ContinuousClock.Instant)?
    private let containerCacheTTL: Duration

    /// The agent seen above each listener, keyed by the listener's identity.
    /// Not a cache, since nothing can rebuild it once the agent is gone, so
    /// `forgetEverything` leaves it alone and only a listener exiting drops it.
    private var launchers: [String: AgentLauncher] = [:]

    /// Most recent tree, kept so a Force Stop can reach descendants that have
    /// already reparented to launchd.
    private var lastTree: ProcessTree?

    /// Inputs and output of the last full pipeline run. A tick whose sockets and
    /// options match returns this result instead of rebuilding it.
    private var lastRun: CompletedScan?

    private struct CompletedScan {
        let sockets: Set<ListeningSocket>
        let options: ScanOptions
        let result: ScanResult
        /// Every service root as it was at scan time. A root can die or be
        /// adopted by launchd without a single socket moving: an agent session
        /// that ends kills the shell above a dev server, and a `pnpm` that exits
        /// leaves its listening `node` behind. The socket set alone would miss
        /// both, keep the row from turning orphaned, and leave Stop aimed at a
        /// launcher that no longer exists.
        let roots: [ProcessSnapshot]
        /// Every remembered agent that was alive at scan time. One exiting
        /// turns its servers ended, and nothing about their sockets or roots
        /// has to move for that: the shell above a server can outlive its agent.
        let agents: [ProcessSnapshot]

        init(sockets: Set<ListeningSocket>, options: ScanOptions, result: ScanResult, agents: [ProcessSnapshot]) {
            self.sockets = sockets
            self.options = options
            self.result = result
            self.roots = Array(Set(result.everyService.filter(\.hasHostProcess).map(\.rootProcess)))
            self.agents = agents
        }
    }

    public init(
        scanner: ListenerScanner = ListenerScanner(),
        inspector: ProcessInspector = ProcessInspector(),
        resolver: any ProjectResolving = ProjectResolver(),
        engine: DetectionEngine = DetectionEngine(),
        classifier: ListenerClassifier = ListenerClassifier(),
        iconResolver: IconResolver = IconResolver(),
        lister: ContainerLister = ContainerLister(),
        projectCacheTTL: Duration = .seconds(60),
        containerCacheTTL: Duration = .seconds(30)
    ) {
        self.scanner = scanner
        self.inspector = inspector
        self.resolver = resolver
        self.engine = engine
        self.classifier = classifier
        self.iconResolver = iconResolver
        self.lister = lister
        self.projectCacheTTL = projectCacheTTL
        self.containerCacheTTL = containerCacheTTL
    }

    public func processTree() -> ProcessTree? { lastTree }

    /// Runs the pipeline and reports what the UI should show.
    ///
    /// The socket set is read on every call, because it is the only cheap thing
    /// that says whether anything changed. When it matches the last run, and the
    /// options do too, nothing downstream of `lsof` can have moved, so the cached
    /// result comes back with `didRebuild` false and the caller can leave its own
    /// state alone.
    ///
    /// `reloadingFromDisk` is the manual Refresh button. It drops every cache that
    /// reads the filesystem, which is the only way to pick up a manifest, an icon
    /// or an installed dependency that changed under a process that kept running.
    public func refresh(
        options: ScanOptions = .default,
        reloadingFromDisk: Bool = false
    ) async throws -> ScanUpdate {
        let sockets = try scanner.scan()
        guard !sockets.isEmpty else {
            await forgetEverything()
            return ScanUpdate(result: .empty, tree: nil, didRebuild: true)
        }

        let socketSet = Set(sockets)
        if reloadingFromDisk {
            await forgetEverything()
        } else if let last = lastRun, last.sockets == socketSet, last.options == options,
                  !anyRootMoved(since: last) {
            return ScanUpdate(result: last.result, tree: lastTree, didRebuild: false)
        }

        let listenerPIDs = Set(sockets.map(\.pid))
        let tree = buildTree(listenerPIDs: listenerPIDs)
        lastTree = tree

        // Asked only when a forwarder is actually holding a port. Combined with
        // the socket-set short circuit above, a machine running no containers
        // never spawns `docker` at any point, and one that is running them is
        // asked at most once per `containerCacheTTL`.
        let hasForwarder = listenerPIDs.contains { tree.process($0).map(ContainerRuntime.isForwarder) ?? false }
        let containers = hasForwarder ? await containerInventory() : []

        let assembled = assembleServices(sockets: sockets, listenerPIDs: listenerPIDs, tree: tree, containers: containers)
        let liveListeners = Set(listenerPIDs.compactMap { tree.process($0)?.identity })
        launchers = launchers.filter { liveListeners.contains($0.key) }
        let services = await withVersions(assembled)
        let visible = services.filter { options.showAllListeners || $0.classification != .systemNoise }
        let hidden = services.filter { !options.showAllListeners && $0.classification == .systemNoise }

        let agentTools = visible.filter { $0.classification == .agentTool }
        let (projectServices, standalone) = split(visible.filter { $0.classification != .agentTool })
        let grouper = ProjectGrouper(groupSiblingRepositories: options.groupSiblingRepositories)

        let result = ScanResult(
            services: visible,
            groups: grouper.group(projectServices),
            standalone: standalone,
            agentTools: agentTools,
            allSockets: sockets,
            hidden: hidden
        )

        let liveAgents = Set(launchers.values.filter { $0.isAlive(in: tree) }.map(\.process))
        lastRun = CompletedScan(sockets: socketSet, options: options, result: result, agents: Array(liveAgents))
        return ScanUpdate(result: result, tree: tree, didRebuild: true)
    }

    /// One `proc_pidinfo` per root and per live agent per tick, a few
    /// microseconds each, paid deliberately. A root that is gone, recycled or
    /// reparented forces a rebuild, and so does an agent that is gone.
    private func anyRootMoved(since last: CompletedScan) -> Bool {
        last.roots.contains { moved($0, orReparented: true) } || last.agents.contains { moved($0, orReparented: false) }
    }

    private func moved(_ process: ProcessSnapshot, orReparented: Bool) -> Bool {
        guard let info = inspector.bsdInfo(pid: process.pid) else { return true }
        let identity = ProcessSnapshot.identity(
            pid: process.pid,
            startTime: Date(timeIntervalSince1970: TimeInterval(info.pbi_start_tvsec))
        )
        return identity != process.identity || (orReparented && pid_t(info.pbi_ppid) != process.parentPID)
    }

    /// Memory and CPU for the pids the caller asked about, sampled fresh. One
    /// `proc_pidinfo` call per pid, so the caller passes only what it will draw.
    public func sampleTasks(of pids: some Collection<pid_t>) -> [pid_t: TaskSample] {
        var sampled: [pid_t: TaskSample] = [:]
        sampled.reserveCapacity(pids.count)
        for pid in pids {
            if let sample = inspector.taskSample(pid: pid) { sampled[pid] = sample }
        }
        return sampled
    }

    /// Versions are resolved concurrently because one of them may have to ask a
    /// binary for its version, and a slow interpreter must not hold up the rest.
    private func withVersions(_ services: [RunningService]) async -> [RunningService] {
        await withTaskGroup(of: (Int, String?).self) { group in
            for (index, service) in services.enumerated() {
                group.addTask { [versionResolver] in
                    (index, await versionResolver.version(for: service))
                }
            }

            var resolved = services
            for await (index, version) in group { resolved[index].version = version }
            return resolved
        }
    }

    // MARK: - Pipeline

    /// Full metadata is only read for listener processes and their ancestors.
    /// Everything else gets the cheap parent link needed to walk the tree.
    private func buildTree(listenerPIDs: Set<pid_t>) -> ProcessTree {
        var tree = ProcessTree(processes: inspector.processSkeleton())

        var detailed = listenerPIDs
        for pid in listenerPIDs {
            for ancestor in tree.ancestors(of: pid) { detailed.insert(ancestor.pid) }
        }

        func detail(_ pids: Set<pid_t>) {
            for pid in pids {
                guard let light = tree.process(pid) else { continue }
                // A cached parent goes stale when launchd adopts the process, and a
                // stale one hides exactly the orphan `Lineage.isOrphaned` looks for.
                if let cached = processCache[light.identity], cached.parentPID == light.parentPID {
                    tree.replace(cached)
                } else if let full = inspector.snapshot(pid: pid) {
                    processCache[light.identity] = full
                    tree.replace(full)
                }
            }
        }
        detail(detailed)
        // A daemonized server left Claude Code's tree, so its recorded pid needs a name to match.
        detail(Set(listenerPIDs.compactMap { tree.process($0)?.agentSession?.agentPID }).subtracting(detailed))

        pruneProcessCache(against: tree)
        return tree
    }

    private func assembleServices(
        sockets: [ListeningSocket],
        listenerPIDs: Set<pid_t>,
        tree: ProcessTree,
        containers: [ContainerSnapshot]
    ) -> [RunningService] {
        var socketsByRepresentative: [pid_t: [ListeningSocket]] = [:]

        for socket in sockets {
            let representative = Self.representative(for: socket.pid, listenerPIDs: listenerPIDs, tree: tree)
            socketsByRepresentative[representative, default: []].append(socket)
        }

        let serviceRoots = Set(socketsByRepresentative.keys)
        return socketsByRepresentative.flatMap { representative, owned in
            build(
                representative: representative,
                sockets: owned,
                tree: tree,
                serviceRoots: serviceRoots,
                containers: containers
            )
        }
        .sorted { lhs, rhs in
            if lhs.classification != rhs.classification { return lhs.classification < rhs.classification }
            return lhs.port < rhs.port
        }
    }

    /// One process usually produces one service. A container forwarder produces
    /// one per container it publishes for, plus a residual row for any port no
    /// container claimed.
    private func build(
        representative: pid_t,
        sockets: [ListeningSocket],
        tree: ProcessTree,
        serviceRoots: Set<pid_t>,
        containers: [ContainerSnapshot]
    ) -> [RunningService] {
        guard let listener = tree.process(representative) else { return [] }
        let root = tree.logicalRoot(of: representative, serviceRoots: serviceRoots) ?? listener

        guard !containers.isEmpty, ContainerRuntime.isForwarder(listener) else {
            return [hostService(listener: listener, root: root, sockets: sockets, tree: tree)]
        }

        let split = ContainerAttribution.attribute(sockets: sockets, to: containers)
        // Nothing matched, so this forwarder is publishing for containers the
        // daemon did not report. Collapses to exactly the row it had before.
        guard !split.owned.isEmpty else {
            return [hostService(listener: listener, root: root, sockets: sockets, tree: tree)]
        }

        var rows = split.owned.map {
            containerService(container: $0.container, sockets: $0.sockets, listener: listener, root: root)
        }
        if !split.residual.isEmpty {
            rows.append(hostService(listener: listener, root: root, sockets: split.residual, tree: tree))
        }
        return rows
    }

    private func hostService(
        listener: ProcessSnapshot,
        root: ProcessSnapshot,
        sockets: [ListeningSocket],
        tree: ProcessTree
    ) -> RunningService {
        let cwdProject = listener.workingDirectoryURL.flatMap { cachedProject(for: $0) }
        let ports = Set(sockets.map(\.port)).sorted()
        let ancestors = tree.ancestors(of: listener.pid, limit: Lineage.ancestorDepth)
        let related = (ancestors.prefix(4) + tree.descendants(of: listener.pid, limit: 12))
            .map(\.command)
            .filter { !$0.isEmpty }

        let context = DetectionContext(process: listener, project: cwdProject, ports: ports, relatedCommands: related)
        let detection = engine.detect(context)
        // A plugin worker inherits the cwd of whichever session spawned it, so
        // that directory says nothing about what the process belongs to.
        let project = detection.type == .claudeCodePlugin ? nil : cwdProject
        let primary = Self.primarySocket(from: sockets, type: detection.type)
        let isOrphaned = Lineage.isOrphaned(
            root: root,
            category: detection.type.category,
            tree: tree,
            cwdProject: project,
            executableProject: root.resolvedExecutablePath.flatMap {
                cachedProject(for: URL(fileURLWithPath: $0).deletingLastPathComponent())
            }
        )
        // An orphan skips the ephemeral-port rule: a `workerd` whose `wrangler`
        // died binds nothing else, and it is exactly what this app exists to show.
        let classification = classifier.classify(
            process: listener, detection: detection, project: project, ports: isOrphaned ? [] : ports
        )
        let agentAbove = Lineage.agentProcess(among: ancestors)
        if let agentAbove {
            launchers[listener.identity] = AgentLauncher(kind: agentAbove.kind, process: agentAbove.process)
        }
        let remembered = agentAbove == nil
            ? launchers[listener.identity].map { (kind: $0.kind, alive: $0.isAlive(in: tree)) }
            : nil
        let origin = Lineage.origin(
            isOrphaned: isOrphaned,
            isUserManaged: classification.isUserManaged,
            liveAncestor: agentAbove?.kind,
            remembered: remembered,
            marker: listener.agentSession,
            liveness: { Lineage.liveness(of: $0, tree: tree, runningNames: self.inspector.runningProcessNames) }
        )

        return RunningService(
            id: "\(listener.identity)-\(primary.port)",
            listenerProcess: listener,
            rootProcess: root,
            sockets: sockets.sorted { $0.port < $1.port },
            primarySocket: primary,
            detection: detection,
            classification: classification,
            project: project,
            origin: origin
        )
    }

    /// The forwarder is shared by every row it produces, which is why the id is
    /// keyed on the container instead. A container restart on Docker Desktop gives
    /// the proxy a new pid, and an id built from that would churn on every restart
    /// and drop the row's selection and busy state with it.
    private func containerService(
        container: ContainerSnapshot,
        sockets: [ListeningSocket],
        listener: ProcessSnapshot,
        root: ProcessSnapshot
    ) -> RunningService {
        let project = container.workingDirectoryURL.flatMap { cachedProject(for: $0) }
        let ports = Set(sockets.map(\.port)).sorted()

        let context = DetectionContext(process: listener, project: project, ports: ports, container: container)
        let detection = engine.detect(context)
        let primary = Self.primarySocket(from: sockets, type: detection.type)

        return RunningService(
            id: "container-\(container.id)-\(primary.port)",
            listenerProcess: listener,
            rootProcess: root,
            sockets: sockets.sorted { $0.port < $1.port },
            primarySocket: primary,
            detection: detection,
            classification: classifier.classify(
                process: listener,
                detection: detection,
                project: project,
                ports: ports,
                isContainer: true
            ),
            project: project,
            container: container
        )
    }

    private func split(_ services: [RunningService]) -> (project: [RunningService], standalone: [RunningService]) {
        var project: [RunningService] = []
        var standalone: [RunningService] = []
        for service in services {
            let isInfrastructure = service.type.category == .database || service.type.category == .infrastructure
            // A bare directory is not a project. Grouping under it produces
            // headings like "ondra ~" for anything started from the home folder.
            let hasProject = service.project.map { $0.rootKind != .directory } ?? false
            if hasProject && !isInfrastructure {
                project.append(service)
            } else {
                standalone.append(service)
            }
        }
        return (project, standalone)
    }

    // MARK: - Caches

    /// A container renamed or re-imaged while its published ports stayed put keeps
    /// its old facts until the socket set moves or the user presses Refresh. On
    /// Docker Desktop that self-corrects, a restart gives the per-port proxy a new
    /// pid. On OrbStack one helper binds every port, so the socket set can be
    /// byte-identical across a restart and the row stays stale until Refresh.
    private func containerInventory() async -> [ContainerSnapshot] {
        if let cache = containerCache, cache.expires > .now { return cache.containers }

        let containers = await lister.list()
        containerCache = (containers, .now + containerCacheTTL)
        return containers
    }

    private func cachedProject(for directory: URL) -> ProjectSnapshot? {
        let key = directory.path
        if let entry = projectCache[key], entry.expires > .now { return entry.snapshot }

        let resolved = resolver.resolve(serviceDirectory: directory)
            .map { snapshot in snapshot.withIcon(path: iconResolver.projectIconPath(for: snapshot)) }
        projectCache[key] = (resolved, .now + projectCacheTTL)
        return resolved
    }

    /// The live pid set is only needed when the cache is actually over its bound,
    /// which is rare, so it is built inside the guard rather than at every scan.
    private func pruneProcessCache(against tree: ProcessTree) {
        guard processCache.count > 512 else { return }
        let live = Set(tree.allProcesses.map(\.pid))
        processCache = processCache.filter { _, snapshot in live.contains(snapshot.pid) }
    }

    /// The one place that drops cached state. Everything that resets anything goes
    /// through here, so a new cache cannot be forgotten by one caller and cleared
    /// by another.
    public func forgetEverything() async {
        projectCache.removeAll()
        processCache.removeAll()
        containerCache = nil
        lastRun = nil
        lastTree = nil
        await versionResolver.invalidate()
    }
}
