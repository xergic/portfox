import Foundation
import Observation
import PortfoxKit

/// State that belongs to the dashboard alone. Kept out of `AppState` so the
/// popover carries none of it and so closing the window can discard it.
@MainActor
@Observable
final class DashboardState {
    enum Scope: Hashable {
        case all, development, web, api, infrastructure, leftBehind, system, ignored
        case project(String)

        func title(in result: ScanResult) -> String {
            switch self {
            case .all: String(localized: "All Services", comment: "Dashboard sidebar scope showing all visible services")
            case .development: String(localized: "Development", comment: "Dashboard sidebar scope showing development services")
            case .web: String(localized: "Web", comment: "Dashboard sidebar category showing web services")
            case .api: String(localized: "API", comment: "Dashboard sidebar category showing API and tooling services")
            case .infrastructure: String(localized: "Infrastructure", comment: "Dashboard sidebar scope showing databases and daemons")
            case .leftBehind:
                String(localized: "Left Behind", comment: "Dashboard sidebar scope showing orphaned, ended, or duplicate services")
            case .system: String(localized: "System", comment: "Dashboard sidebar scope showing system listeners")
            case .ignored: String(localized: "Ignored", comment: "Dashboard sidebar scope showing ignored services")
            case .project(let id):
                result.groups.first { $0.id == id }?.project.name
                    ?? String(localized: "Project", comment: "Fallback dashboard title when a selected project is no longer present")
            }
        }
    }

    var scope: Scope = .all
    var sortColumn: ServiceColumn?
    var ascending = true
    var search = ""
    var selectedServiceID: String?

    enum ProbeOutcome {
        case success(HTTPProbeResult)
        case failure(String)
    }

    private(set) var probes: [String: ProbeOutcome] = [:]
    private(set) var probingServiceIDs: Set<String> = []

    private let probe = HTTPProbe()

    func selection(among services: [RunningService]) -> RunningService? {
        if let selectedServiceID, let match = services.first(where: { $0.id == selectedServiceID }) {
            return match
        }
        return services.first
    }

    func rows(in state: AppState) -> [RunningService] {
        let source = scope == .ignored ? state.ignoredResult : state.result
        let matches = source.matching(search)
        let services: [RunningService]
        switch scope {
        case .all, .ignored:
            services = state.sections(of: matches, showsStoppedPins: false).drawingOrder
        case .development: services = matches.groups.flatMap(\.services)
        case .web: services = matches.services.filter { $0.type.category == .web }
        case .api: services = matches.services.filter { $0.type.category == .api || $0.type.category == .tooling }
        case .system: services = matches.services.filter { $0.classification == .systemNoise }
        case .infrastructure: services = matches.standalone
        case .leftBehind:
            let ids = Set(state.leftBehindServices.map(\.id))
            services = matches.services.filter { ids.contains($0.id) }
        case .project(let id):
            // Search can regroup siblings, so use the original group's membership.
            let ids = Set(source.groups.first { $0.id == id }?.services.map(\.id) ?? [])
            services = matches.services.filter { ids.contains($0.id) }
        }
        guard let sortColumn else { return services }
        return services.sorted { ascending ? sortColumn.before($0, $1) : sortColumn.before($1, $0) }
    }

    // MARK: - HTTP probe

    func probeResult(for service: RunningService) -> ProbeOutcome? {
        probes[service.id]
    }

    func isProbing(_ service: RunningService) -> Bool {
        probingServiceIDs.contains(service.id)
    }

    /// Runs only when asked. Nothing probes on the refresh tick, so an open
    /// dashboard never hits the user's dev servers in the background.
    func runProbe(for service: RunningService) async {
        guard let url = service.localURL, !probingServiceIDs.contains(service.id) else { return }

        probingServiceIDs.insert(service.id)
        Telemetry.send(.serviceInspected(service))
        defer { probingServiceIDs.remove(service.id) }

        do {
            probes[service.id] = .success(try await probe.probe(url))
        } catch {
            probes[service.id] = .failure(error.localizedDescription)
        }
    }

    /// A restarted service keeps its port but gets a new identity, so its old
    /// response would otherwise be shown against a process that never sent it.
    func forgetProbes(missingFrom result: ScanResult) {
        let live = Set(result.services.map(\.id))
        probes = probes.filter { live.contains($0.key) }
    }
}
