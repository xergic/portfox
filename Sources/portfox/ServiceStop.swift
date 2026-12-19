import Darwin
import PortfoxKit

enum ServiceStop {
    static func candidate(port: Int, result: ScanResult) throws -> RunningService {
        let owners = Set(result.allSockets.filter { $0.port == port }.map(\.pid))
        let services = result.everyService.filter { $0.sockets.contains { $0.port == port } }
        guard owners.count == 1, services.count == 1, let service = services.first else {
            throw CLIError.refused("Expected exactly one listener and one resolved service on port \(port).")
        }
        guard service.hasHostProcess, service.classification == .developmentService,
              service.projectIdentifiesService, owners.contains(service.listenerProcess.pid) else {
            throw CLIError.refused("Port \(port) must belong to a project-backed host development service.")
        }
        return service
    }

    static func run(
        port: Int, expectedIdentity: String?, result: ScanResult
    ) async throws -> RunningService {
        let service = try candidate(port: port, result: result)
        let listener = service.listenerProcess
        if let expectedIdentity, expectedIdentity != listener.identity {
            throw CLIError.refused("Listener identity changed. Inspect port \(port) again.")
        }

        let sockets = try ListenerScanner().scan()
        let inspector = ProcessInspector()
        let tree = ProcessTree(processes: inspector.processSkeleton())
        let subtree = Set([listener.pid] + tree.descendants(of: listener.pid).map(\.pid))
        let currentSockets = Set(sockets.filter { subtree.contains($0.pid) || $0.port == port })
        let knownSockets = Set(service.sockets.filter { $0.pid == listener.pid })
        guard !currentSockets.isEmpty, currentSockets == knownSockets else {
            throw CLIError.refused("Listener sockets changed or another listener shares its process tree.")
        }

        let outcome = await ProcessController().stopListener(service)
        switch outcome {
        case .exited:
            let sockets = try ListenerScanner().scan()
            guard !sockets.contains(where: { $0.port == port }) else {
                throw CLIError(code: "still_listening", message: "Port \(port) still has a listener. Inspect it again.")
            }
            return service
        case .notFound: throw CLIError.refused("Listener changed or exited. Inspect port \(port) again.")
        case .notPermitted: throw CLIError.refused("Permission denied for the listener process.")
        case .stillRunning, .exitedLeavingChildren:
            throw CLIError(code: "still_running", message: "Listener did not exit after SIGTERM. Inspect port \(port) again.")
        case .refused(let reason): throw CLIError.refused("Cannot stop \(reason).")
        }
    }
}
