import Foundation
import PortfoxKit

@MainActor
extension AppState {
    /// A full refresh rather than the leftover read alone, so the socket set a
    /// leftover is checked against is current even with automatic refresh off.
    func setShowsLeftovers(_ enabled: Bool) {
        leftovers.setEnabled(enabled)
        if enabled { Task { await refresh(.afterAction) } }
    }

    /// Every tick, because a leftover appears without any socket moving. Costs
    /// one sysctl and a `proc_pidinfo` per leftover pid.
    func refreshLeftovers() async {
        guard leftovers.isEnabled else { return }
        let found = await repository.leftovers()
        let sampled = await repository.sampleTasks(of: Set(found.flatMap(\.pids)))
        // Switched off while the reads were in flight.
        guard leftovers.isEnabled else { return }
        let memory = found.reduce(into: [String: UInt64]()) { memory, leftover in
            memory[leftover.id] = leftover.pids.reduce(0) { $0 + (sampled[$1]?.residentBytes ?? 0) }
        }
        leftovers.update(found, memory: memory)
    }

    /// No Force Stop: a leftover has no row state to carry "stubborn" between
    /// scans, and one that ignores SIGTERM is rare. The message names no pid to
    /// `kill -9`, since by the time it is typed the pid may be someone else's.
    /// One `lsof` first, because a leftover that started listening is a service.
    func stop(_ leftover: LeftoverProcess) async {
        leftovers.setBusy(leftover, true)
        defer { leftovers.setBusy(leftover, false) }
        let listeners = await Task.detached { Set(((try? ListenerScanner().scan()) ?? []).map(\.pid)) }.value
        let outcome = await controller.stop(leftover, listeners: listeners)
        await refreshLeftovers()
        if case .stillRunning = outcome {
            report(String(
                localized: "\(leftover.displayName) ignored the stop signal and is still running.",
                comment: "Error banner when a leftover agent process ignores SIGTERM; placeholder is the process name"
            ))
        } else if let problem = Self.message(for: outcome, name: leftover.displayName) {
            report(problem)
        }
    }
}
