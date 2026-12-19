import Foundation
import PortfoxKit

struct ServiceRow: Encodable {
    let port: Int
    let name: String
    let type: String
    let classification: String
    let pid: pid_t
    let identity: String?
    let cwd: String?
    let projectRoot: String?
    let localURL: URL?
    let browserURL: URL?
    let origin: String?
    let sockets: [ListeningSocket]
    let originalPort: Int?

    init(_ service: RunningService, originalPort: Int? = nil) {
        let listener = service.listenerProcess
        port = service.port
        name = service.displayName
        type = service.type.rawValue
        classification = service.classification.rawValue
        pid = listener.pid
        identity = listener.startTime == nil ? nil : listener.identity
        cwd = listener.workingDirectory
        projectRoot = service.project?.root.path
        localURL = service.localURL
        browserURL = service.browserURL
        origin = service.origin?.label
        sockets = service.sockets
        self.originalPort = originalPort
    }

    var text: String {
        let ports = Set(sockets.map(\.port)).sorted().map { ":\($0)" }.joined(separator: ", ")
        let original = originalPort.map { "  duplicate of :\($0)" } ?? ""
        let launcher = origin.map { "  \($0)" } ?? ""
        return "\(ports)\t\(name) [\(classification)]\tpid \(pid)\t\(cwd ?? projectRoot ?? "")\(original)\(launcher)"
    }
}

struct LeftoverRow: Encodable {
    let pid: pid_t
    let type: String
    let origin: String
    let cwd: String?

    init(_ leftover: LeftoverProcess) {
        pid = leftover.root.pid
        type = leftover.type.rawValue
        origin = leftover.origin.label
        cwd = leftover.root.workingDirectory
    }

    var text: String { "pid \(pid)\t\(type)\t\(origin)\t\(cwd ?? "")" }
}

struct Inspection: Encodable {
    let port: Int
    let listeners: [ListeningSocket]
    let services: [ServiceRow]

    var text: String {
        let owners = listeners.map { "\($0.displayHost):\($0.port)\tpid \($0.pid)" }
        let details = services.map { service in
            [service.text, service.identity.map { "identity \($0)" }, service.browserURL?.absoluteString]
                .compactMap { $0 }
                .joined(separator: "\n")
        }
        let lines = owners + details
        return lines.isEmpty ? "No listeners found on :\(port)." : lines.joined(separator: "\n")
    }
}

struct StopResult: Encodable {
    let port: Int
    let pid: pid_t
    let status = "stopped"
}

enum CommandResult: Sendable {
    case services([ServiceRow])
    case inspection(Inspection)
    case leftovers([LeftoverRow])
    case stopped(StopResult)
}

extension CLIRequest {
    func execute() async throws -> CommandResult {
        let repository = ServiceRepository()
        let options = ScanOptions(groupSiblingRepositories: false, resolveVersions: false)
        let result = try await repository.refresh(options: options).result
        switch self {
        case .help:
            throw CLIError.usage("Use portfox --help.")
        case .list:
            return .services(result.services.map { ServiceRow($0) })
        case .find(let path):
            let checkout = try Checkout(path)
            return .services(result.services.filter(checkout.contains).map { ServiceRow($0) })
        case .inspect(let port):
            let inspection = Inspection(
                port: port,
                listeners: result.allSockets.filter { $0.port == port },
                services: result.everyService.filter { $0.sockets.contains { $0.port == port } }.map { ServiceRow($0) }
            )
            return .inspection(inspection)
        case .duplicates:
            let originals = result.duplicateOriginalPorts
            let rows = result.services.compactMap { service in
                originals[service.id].map { ServiceRow(service, originalPort: $0) }
            }
            return .services(rows)
        case .leftovers:
            let rows = await repository.leftovers().map(LeftoverRow.init)
            return .leftovers(rows)
        case .stop(let port, let identity):
            let service = try await ServiceStop.run(port: port, expectedIdentity: identity, result: result)
            let outcome = StopResult(port: port, pid: service.listenerProcess.pid)
            return .stopped(outcome)
        }
    }
}
