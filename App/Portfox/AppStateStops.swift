import Foundation
import PortfoxKit

@MainActor
extension AppState {
    /// What `LeftBehindBanner` offers to stop: every row whose badge says
    /// nothing will stop it, Orphaned or Ended, and every copy marked Duplicate.
    /// Read off `result`, so an ignored server is never stopped from here.
    var leftBehindServices: [RunningService] {
        result.services.filter { service in
            service.container == nil
                && (service.origin?.isAbandoned == true || duplicateOriginalPorts[service.id] != nil)
        }
    }

    /// Only the rows the user confirmed that still qualify, so a set that moved
    /// between the two presses never stops a server the question did not name.
    func stopLeftBehind(confirmed ids: Set<String>) async {
        await stopEach(leftBehindServices.filter { ids.contains($0.id) })
    }

    /// Stops every service under one project heading.
    func stopAll(in group: ProjectGroup) async {
        await stopEach(group.services)
    }

    /// Stops every dev server on screen, and nothing else.
    ///
    /// Databases and daemons are left alone even though they are listed, for the
    /// reason on `ServiceClass.isUserManaged`. A menu bar button two presses from
    /// the user's Postgres is a bad trade for a rare want, and Restart already
    /// draws the same line.
    func stopAllVisible(confirmed ids: Set<String>) async {
        await stopEach(stoppableServices.filter { ids.contains($0.id) })
    }

    var stoppableServices: [RunningService] {
        result.services.filter(\.classification.isUserManaged)
    }

    func measure(_ service: RunningService, tree: ProcessTree?) -> StopFootprint {
        let inspector = ProcessInspector()
        return StopFootprint.measure(
            service, tree: tree ?? ProcessTree(processes: []), currentIdentity: inspector.currentIdentity
        ) { inspector.taskSample(pid: $0)?.residentBytes }
    }

    /// Footprints overlap when two rows share a root, so each pid counts once.
    func reportFreed(_ footprints: [StopFootprint]) {
        let inspector = ProcessInspector()
        let merged = footprints.reduce(into: [pid_t: StopFootprint.Entry]()) { $0.merge($1.entries) { first, _ in first } }
        freedMemory.add(StopFootprint(entries: merged).freed { inspector.currentIdentity(pid: $0) == $1 })
    }
}
