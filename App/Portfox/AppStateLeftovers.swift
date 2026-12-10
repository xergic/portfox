import Foundation
import PortfoxKit

@MainActor
extension AppState {
    func setShowsLeftovers(_ enabled: Bool) {
        leftovers.setEnabled(enabled)
        Task { await refreshLeftovers() }
    }

    /// Every tick, because a leftover appears without any socket moving. Costs
    /// one sysctl and a `proc_pidinfo` per leftover pid.
    func refreshLeftovers() async {
        guard leftovers.isEnabled else { return }
        let found = await repository.leftovers()
        let sampled = await repository.sampleTasks(of: Set(found.flatMap(\.pids)))
        let memory = found.reduce(into: [String: UInt64]()) { memory, leftover in
            memory[leftover.id] = leftover.pids.reduce(0) { $0 + (sampled[$1]?.residentBytes ?? 0) }
        }
        leftovers.update(found, memory: memory)
    }

    /// No Force Stop: a leftover has no row state to carry "stubborn" between
    /// scans, and one that ignores SIGTERM is rare enough to name its pid.
    func stop(_ leftover: LeftoverProcess) async {
        leftovers.setBusy(leftover, true)
        defer { leftovers.setBusy(leftover, false) }
        let outcome = await controller.stop(leftover, tree: await repository.processTree())
        await refreshLeftovers()
        let name = leftover.displayName
        switch outcome {
        case .exited, .notFound:
            break
        case .exitedLeavingChildren(let pids):
            report("\(name) stopped. PID \(pids.map(String.init).joined(separator: ", ")) ignored the stop signal.")
        case .stillRunning:
            report("\(name) ignored the stop signal. Run kill -9 \(leftover.root.pid) to force it.")
        case .notPermitted:
            report("\(name) belongs to another user, so Portfox cannot stop it.")
        case .refused(let reason):
            report("Portfox will not signal a \(reason).")
        }
    }
}
