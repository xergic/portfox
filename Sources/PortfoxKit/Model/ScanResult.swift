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
