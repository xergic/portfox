import Foundation
import MCP
import System

/// Exercise the bundled executable exactly as a client would, without calling any service tools.
enum ServerCheck {
    static func run(manage: Bool) async throws {
        let input = Pipe()
        let output = Pipe()
        let process = Process()
        process.executableURL = Bundle.main.executableURL
        process.arguments = manage ? ["mcp", "--manage"] : ["mcp"]
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        let deadline = Task {
            try await Task.sleep(for: .seconds(10))
            if process.isRunning { process.terminate() }
        }
        defer {
            deadline.cancel()
            if process.isRunning { process.terminate() }
        }
        let transport = StdioTransport(
            input: FileDescriptor(rawValue: output.fileHandleForReading.fileDescriptor),
            output: FileDescriptor(rawValue: input.fileHandleForWriting.fileDescriptor)
        )
        let client = Client(name: "portfox-check", version: "1.0")
        try await client.connect(transport: transport)
        let tools = try await client.listTools().tools
        await client.disconnect()
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        let read = ["list_services", "find_service", "inspect_port", "list_duplicates", "list_leftovers"]
        let write = ["stop_service"]
        guard process.terminationStatus == 0, Set(tools.map(\.name)) == Set(manage ? read + write : read) else {
            throw CLIError.refused("Unexpected MCP tools or server exit. Check this app build.")
        }
    }
}
