import Foundation
import MCP
import PortfoxKit

enum PortfoxTool: String, CaseIterable {
    case list = "list_services"
    case find = "find_service"
    case inspect = "inspect_port"
    case duplicates = "list_duplicates"
    case leftovers = "list_leftovers"
    case stop = "stop_service"

    var description: String {
        switch self {
        case .list: "List visible local services, checkouts, ports and origins."
        case .find: "Find existing development servers in an absolute checkout directory before starting another."
        case .inspect: "Inspect all owners of a TCP port and get the listener identity for an approved stop."
        case .duplicates: "Find duplicate development servers and their original ports."
        case .leftovers: "List background processes left by agents without listening ports."
        case .stop: "Send SIGTERM to one verified development listener. Requires user approval and identity from inspect_port."
        }
    }

    private var properties: [String: Value] {
        let port: Value = ["type": "integer", "minimum": 1, "maximum": 65535]
        switch self {
        case .find: return ["path": ["type": "string", "description": "Absolute checkout directory"]]
        case .inspect: return ["port": port]
        case .stop:
            return ["port": port, "identity": ["type": "string", "minLength": 1],
                    "confirm": ["type": "boolean", "const": true]]
        default: return [:]
        }
    }

    var definition: Tool {
        Tool(name: rawValue, description: description, inputSchema: [
            "type": "object", "properties": .object(properties), "additionalProperties": false,
            "required": .array(properties.keys.sorted().map(Value.string))
        ], annotations: .init(readOnlyHint: self != .stop, destructiveHint: self == .stop, openWorldHint: false))
    }

    func request(_ arguments: [String: Value]) throws -> CLIRequest {
        guard Set(arguments.keys) == Set(properties.keys) else { throw CLIError.usage("Check the required tool arguments.") }
        switch self {
        case .list: return .list
        case .duplicates: return .duplicates
        case .leftovers: return .leftovers
        case .find:
            guard case .string(let path) = arguments["path"], path.hasPrefix("/"), !path.utf8.contains(0) else {
                throw CLIError.usage("Pass an absolute checkout path.")
            }
            return .find(path: path)
        case .inspect, .stop:
            guard case .int(let port) = arguments["port"], (1...65535).contains(port) else {
                throw CLIError.usage("Provide a TCP port from 1 to 65535.")
            }
            if self == .inspect { return .inspect(port: port) }
            guard arguments["confirm"] == .bool(true), case .string(let identity) = arguments["identity"], !identity.isEmpty else {
                throw CLIError.refused("Inspect the port and confirm the exact listener before stopping.")
            }
            return .stop(port: port, expectedIdentity: identity)
        }
    }

    static func serve(manage: Bool) async throws {
        let server = Server(name: "portfox", version: "1.0.0")
        for tool in allCases where manage || tool != .stop {
            await server.addTool(tool.definition) { arguments, _ in
                do {
                    let request = try tool.request(arguments)
                    let result = try await request.execute()
                    let encoded: Value
                    switch result {
                    case .services(let rows): encoded = ["services": try Value(encoding: rows)]
                    case .inspection(let inspection): encoded = try Value(encoding: inspection)
                    case .leftovers(let rows): encoded = ["leftovers": try Value(encoding: rows)]
                    case .stopped(let outcome): encoded = try Value(encoding: outcome)
                    }
                    let text = String(decoding: try JSONEncoder().encode(encoded), as: UTF8.self)
                    return .init(content: [.text(text)], structuredContent: encoded)
                } catch let error as CLIError {
                    return .error(error.message)
                } catch {
                    return .error("Portfox could not complete the command. Refresh services and try again.")
                }
            }
        }
        try await server.start(transport: StdioTransport())
        try await server.waitUntilFinished()
    }
}
