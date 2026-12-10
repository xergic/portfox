import Foundation

/// The stateless rules `build` applies: which listener stands for a service,
/// and which of its sockets the row shows.
extension ServiceRepository {
    /// A listener whose ancestor is also a listener in the same directory is part
    /// of that ancestor's service, not a service of its own. This is what folds
    /// `workerd` into the `wrangler` process that spawned it.
    ///
    /// Two rules keep this from over-merging. The walk stops at a shell, terminal
    /// or application bundle, so a dev server is never absorbed into the editor
    /// that happens to sit above it. And both working directories must be known
    /// and equal, because an unknown directory is not evidence of anything.
    public static func representative(for pid: pid_t, listenerPIDs: Set<pid_t>, tree: ProcessTree) -> pid_t {
        guard let start = tree.process(pid), let directory = start.workingDirectory else { return pid }
        var best = pid

        for ancestor in tree.ancestors(of: pid) {
            guard ProcessRole.of(ancestor) != .boundary else { break }
            guard listenerPIDs.contains(ancestor.pid),
                  ancestor.uid == start.uid,
                  ancestor.workingDirectory == directory
            else { continue }
            best = ancestor.pid
        }
        return best
    }

    /// Debug and inspector ports are never the port a user wants to see.
    static let demotedPorts: Set<Int> = [9229, 9230, 9231, 5858, 6499, 19001]
    /// macOS hands out ephemeral source ports from here up.
    static let ephemeralPortFloor = 49152

    static func primarySocket(from sockets: [ListeningSocket], type: ServiceType) -> ListeningSocket {
        precondition(!sockets.isEmpty, "a service is only built from at least one socket")

        // A default port ranks by its position in the type's list rather than by
        // its number, so Mailpit shows its web UI on 8025 and not SMTP on 1025.
        func rank(_ socket: ListeningSocket) -> (Int, Int) {
            if let preference = type.defaultPorts.firstIndex(of: socket.port) {
                return (0, preference)
            }
            if demotedPorts.contains(socket.port) { return (3, socket.port) }
            if socket.port >= ephemeralPortFloor { return (2, socket.port) }
            return (1, socket.port)
        }

        return sockets.min { rank($0) < rank($1) } ?? sockets[0]
    }
}
