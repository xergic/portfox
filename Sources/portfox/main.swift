import Darwin
import Foundation
import PortfoxKit

struct ErrorOutput: Encodable {
    let code: String
    let message: String
}

let arguments = Array(CommandLine.arguments.dropFirst())
let json = arguments.contains("--json")

func emit(_ value: some Encodable, text: String, to handle: FileHandle = .standardOutput) throws {
    if json {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        handle.write(try encoder.encode(value))
    } else {
        handle.write(Data(text.utf8))
    }
    handle.write(Data([10]))
}

func showRows(_ rows: [ServiceRow]) throws {
    try emit(rows, text: rows.isEmpty ? "No matching services." : rows.map(\.text).joined(separator: "\n"))
}

func run() async throws {
    if arguments.first == "mcp" {
        let flags = arguments.dropFirst()
        guard flags.allSatisfy({ ["--manage", "--check"].contains($0) }) else {
            throw CLIError.usage("Usage: portfox mcp [--manage] [--check]")
        }
        let manage = flags.contains("--manage")
        if flags.contains("--check") {
            try await ServerCheck.run(manage: manage)
            print("Portfox MCP connection verified.")
        } else {
            try await PortfoxTool.serve(manage: manage)
        }
        return
    }
    let request = try CLIRequest(arguments: arguments)
    if request == .help {
        let help = """
        Portfox finds local TCP development services.

        Usage: portfox [COMMAND] [--json]

          list                   List visible services (default).
          find [--cwd PATH]      Find services in the current Git checkout or project.
          inspect PORT           Show listeners, service details and process identity.
          duplicates             List duplicate services and their original ports.
          leftovers              List agent processes without listeners.
          stop PORT --confirm    Send SIGTERM to one project-backed development listener.
            --expect-identity ID Require the identity from inspect to match.
          mcp [--manage] [--check]  Serve MCP over stdio, read-only by default. Check verifies discovery and exits.
          --help                 Show this help.
        """
        try emit(["help": help], text: help)
        return
    }

    switch try await request.execute() {
    case .services(let rows): try showRows(rows)
    case .inspection(let inspection): try emit(inspection, text: inspection.text)
    case .leftovers(let rows):
        try emit(rows, text: rows.isEmpty ? "No leftover processes." : rows.map(\.text).joined(separator: "\n"))
    case .stopped(let outcome):
        try emit(outcome, text: "Stopped listener \(outcome.pid) on :\(outcome.port).")
    }
}

do {
    try await run()
} catch {
    let failure = error as? CLIError
        ?? CLIError(code: "operation_failed", message: "Portfox could not complete the command. Try again.")
    try? emit(ErrorOutput(code: failure.code, message: failure.message),
              text: "portfox: \(failure.message)", to: .standardError)
    exit(failure.code == "usage" ? 2 : 1)
}
