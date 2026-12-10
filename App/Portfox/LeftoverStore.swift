import Foundation
import Observation
import PortfoxKit

/// Processes an agent left running that hold no port. Off by default: a row
/// for something that is not a server is a different promise from the rest of
/// the list, and the user opts into it.
///
/// Memory sits beside the list rather than in it, for the reason on
/// `ProcessMetrics`: it moves every sample, and inside `items` it would redraw
/// the section on every tick.
@Observable
@MainActor
final class LeftoverStore {
    static let defaultsKey = "showsLeftovers"

    private(set) var isEnabled: Bool
    private(set) var items: [LeftoverProcess] = []
    private(set) var memoryByID: [String: UInt64] = [:]
    private(set) var busyIDs: Set<String> = []

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isEnabled = defaults.bool(forKey: Self.defaultsKey)
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        defaults.set(enabled, forKey: Self.defaultsKey)
        if !enabled { update([], memory: [:]) }
    }

    func update(_ leftovers: [LeftoverProcess], memory: [String: UInt64]) {
        if leftovers != items { items = leftovers }
        if memory != memoryByID { memoryByID = memory }
        let live = Set(leftovers.map(\.id))
        if !busyIDs.isSubset(of: live) { busyIDs.formIntersection(live) }
    }

    func setBusy(_ leftover: LeftoverProcess, _ busy: Bool) {
        if busy { busyIDs.insert(leftover.id) } else { busyIDs.remove(leftover.id) }
    }
}
