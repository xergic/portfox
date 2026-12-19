import Foundation

extension AgentSetup {
    typealias JSONObject = [String: Any]

    private func client(_ item: Item) throws -> URL {
        let tool = item.rawValue
        let folders = [home.appendingPathComponent(".local/bin").path, "/opt/homebrew/bin", "/usr/local/bin",
                       "/Applications/Codex.app/Contents/Resources"]
        for folder in folders {
            let url = URL(fileURLWithPath: folder).appendingPathComponent(tool)
            if FileManager.default.isExecutableFile(atPath: url.path) { return url }
        }
        throw Failure("Install the \(tool) CLI in ~/.local/bin or via Homebrew.")
    }

    func run(_ program: URL, _ args: [String], allowMissing: Bool = false) throws -> Data {
        let process = Process()
        process.executableURL = program
        process.arguments = args
        process.currentDirectoryURL = home
        var env = environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:\(home.path)/.local/bin"
        env["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] = "1"
        process.environment = env
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = try capture(process, pipe: pipe)
        if process.terminationStatus == 0 {
            guard !allowMissing || !data.isEmpty else { throw Failure("Empty response from Codex. Refresh and retry.") }
            return data
        }
        let diagnostic = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if allowMissing, process.terminationStatus == 1, diagnostic == "Error: No MCP server named '\(name)' found." {
            return Data()
        }
        // Client diagnostics may include other servers' credentials.
        throw Failure("\(program.lastPathComponent) failed. Check the CLI and its user configuration.")
    }

    /// A client may leave a descendant holding stdout open. Neither EOF nor
    /// termination is a reliable deadline on its own.
    private func capture(_ process: Process, pipe: Pipe) throws -> Data {
        defer { if process.isRunning { process.terminate() } }
        let descriptor = pipe.fileHandleForReading.fileDescriptor
        guard fcntl(descriptor, F_SETFL, O_NONBLOCK) == 0 else { throw Failure("Cannot read the CLI response.") }
        var result = Data()
        var bytes = [UInt8](repeating: 0, count: 8192)
        let deadline = ContinuousClock.now + .seconds(15)
        while ContinuousClock.now < deadline {
            let count = Darwin.read(descriptor, &bytes, bytes.count)
            if count > 0 {
                guard result.count + count <= 1024 * 1024 else { throw Failure("Unexpectedly large CLI response.") }
                result.append(bytes, count: count)
                continue
            }
            if count < 0 && errno != EAGAIN && errno != EINTR { throw Failure("Could not read the CLI response.") }
            if !process.isRunning { return result }
            Thread.sleep(forTimeInterval: 0.02)
        }
        throw Failure("CLI timed out. Check its configuration and refresh.")
    }

    func serverStatus(_ item: Item) throws -> State {
        if item == .codex {
            let data = try run(client(item), ["mcp", "get", name, "--json"], allowMissing: true)
            guard !data.isEmpty else { return .missing }
            guard let config = try JSONSerialization.jsonObject(with: data) as? JSONObject,
                  config["enabled"] as? Bool == true, let transport = config["transport"] as? JSONObject,
                  ["enabled_tools", "disabled_tools", "startup_timeout_sec", "tool_timeout_sec"].allSatisfy({
                      config[$0] == nil || config[$0] is NSNull
                  }) else { return .conflict }
            return access(for: transport.compactMapValues { $0 is NSNull ? nil : $0 })
        }
        if item == .claude { _ = try client(item) }
        let config = try read(item)
        guard let entry = config.servers[name] else { return .missing }
        guard let server = entry as? JSONObject else { return .conflict }
        return access(for: server)
    }

    private func access(for entry: JSONObject) -> State {
        guard Set(entry.keys).isSubset(of: ["type", "command", "args", "env", "env_vars"]),
              entry["type"] == nil || entry["type"] as? String == "stdio",
              entry["env"] == nil || (entry["env"] as? JSONObject)?.isEmpty == true,
              entry["env_vars"] == nil || (entry["env_vars"] as? [String])?.isEmpty == true,
              entry["command"] as? String == executable.path,
              let args = entry["args"] as? [String] else { return .conflict }
        switch args {
        case ["mcp"]: return .readOnly
        case ["mcp", "--manage"]: return .management
        default: return .conflict
        }
    }

    func updateServer(_ item: Item, install: Bool, manage: Bool) throws {
        let args = manage ? ["mcp", "--manage"] : ["mcp"]
        if item == .cursor {
            try updateCursor(install: install, args: args)
            return
        }
        let scope = item == .claude ? ["--scope", "user"] : []
        let command = ["mcp", install ? "add" : "remove"] + scope + [name]
        _ = try run(client(item), install ? command + ["--", executable.path] + args : command)
    }

    private struct Config {
        let data: Data?
        var root: JSONObject
        var servers: JSONObject
    }

    private func read(_ item: Item) throws -> Config {
        let file = path(item)
        var info = stat()
        guard lstat(file.path, &info) == 0 else {
            if errno == ENOENT { return Config(data: nil, root: [:], servers: [:]) }
            throw Failure("Cannot read \(location(item)). Check permissions.")
        }
        guard info.st_mode & S_IFMT == S_IFREG else { throw Failure("Manage this linked configuration manually.") }
        let data = try Data(contentsOf: file)
        guard let root = try JSONSerialization.jsonObject(with: data) as? JSONObject,
              let servers = (root["mcpServers"] ?? JSONObject()) as? JSONObject else {
            throw Failure("Check the mcpServers object in \(location(item)).")
        }
        return Config(data: data, root: root, servers: servers)
    }

    private func updateCursor(install: Bool, args: [String]) throws {
        let url = path(.cursor)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var coordinationError: NSError?
        var failure: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &coordinationError) { file in
            do {
                var config = try read(.cursor)
                if install, config.servers[name] == nil {
                    config.servers[name] = ["command": executable.path, "args": args] as JSONObject
                } else if !install, let entry = config.servers[name] as? JSONObject, access(for: entry) != .conflict {
                    config.servers.removeValue(forKey: name)
                } else {
                    throw Failure("Cursor configuration changed. Refresh and try again.")
                }
                config.root["mcpServers"] = config.servers
                let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
                let data = try JSONSerialization.data(withJSONObject: config.root, options: options)
                let temporary = file.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp")
                let manager = FileManager.default
                guard manager.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
                    throw Failure("Cannot save Cursor configuration. Check file permissions.")
                }
                defer { unlink(temporary.path) }
                guard try read(.cursor).data == config.data else { throw Failure("Cursor configuration changed. Refresh and try again.") }
                if config.data == nil {
                    try manager.moveItem(at: temporary, to: file)
                } else {
                    guard rename(temporary.path, file.path) == 0 else { throw Failure("Could not replace the Cursor configuration.") }
                }
            } catch { failure = error }
        }
        if let error = coordinationError ?? failure { throw error }
    }
}
