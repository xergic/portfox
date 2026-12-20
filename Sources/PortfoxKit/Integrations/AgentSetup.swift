import Foundation

/// User-scoped links and registrations. No shell, sudo, or project configuration.
public struct AgentSetup: Sendable {
    public enum Item: String, CaseIterable, Sendable {
        case cli, agentsSkill, claudeSkill, cursorSkill
        case codex, claude, cursor

        public var isServer: Bool {
            switch self {
            case .codex, .claude, .cursor: true
            default: false
            }
        }
    }

    public enum State: Equatable, Sendable {
        case missing, linked, readOnly, management, conflict
        case unavailable(String)
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
        init(_ message: String) { self.message = message }
    }

    let name: String
    let bundle: URL
    let home: URL
    let environment: [String: String]

    public init(name: String, bundle: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser,
                environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.name = name
        self.bundle = bundle
        self.home = home
        self.environment = environment
    }

    var executable: URL { bundle.appendingPathComponent("Contents/Helpers/\(name)") }

    func target(_ item: Item) -> URL {
        item == .cli ? executable : bundle.appendingPathComponent("Contents/Resources/skills/\(name)")
    }

    func path(_ item: Item) -> URL {
        switch item {
        case .cli: home.appendingPathComponent(".local/bin/\(name)")
        case .agentsSkill: home.appendingPathComponent(".agents/skills/\(name)")
        case .claudeSkill: home.appendingPathComponent(".claude/skills/\(name)")
        case .cursorSkill: home.appendingPathComponent(".cursor/skills/\(name)")
        case .cursor: home.appendingPathComponent(".cursor/mcp.json")
        case .claude:
            if let directory = environment["CLAUDE_CONFIG_DIR"] {
                URL(fileURLWithPath: directory).appendingPathComponent(".claude.json")
            } else {
                home.appendingPathComponent(".claude.json")
            }
        case .codex:
            if let directory = environment["CODEX_HOME"] {
                URL(fileURLWithPath: directory).appendingPathComponent("config.toml")
            } else {
                home.appendingPathComponent(".codex/config.toml")
            }
        }
    }

    public func location(_ item: Item) -> String {
        (path(item).path as NSString).abbreviatingWithTildeInPath
    }

    public func status(_ item: Item) -> State {
        do { return try inspect(item) } catch { return .unavailable(error.localizedDescription) }
    }

    private func inspect(_ item: Item) throws -> State {
        if item.isServer { return try serverStatus(item) }
        let link = path(item).path
        var info = stat()
        guard lstat(link, &info) == 0 else {
            if errno == ENOENT { return .missing }
            throw Failure(String(
                localized: "Cannot inspect \(location(item)). Check permissions.",
                comment: "Error when inspecting an agent integration file or symlink fails; placeholder is the file path"
            ))
        }
        guard info.st_mode & S_IFMT == S_IFLNK else { return .conflict }
        let destination = try FileManager.default.destinationOfSymbolicLink(atPath: link)
        return destination == target(item).path ? .linked : .conflict
    }

    /// The user confirmed the displayed state. Refuse changes made since the sheet opened.
    public func update(_ item: Item, from expected: State, manage: Bool = false) throws {
        guard try inspect(item) == expected, [.missing, .linked, .readOnly, .management].contains(expected) else {
            throw Failure(String(
                localized: "Configuration changed or belongs to another installation. Refresh and check \(location(item)).",
                comment: "Error when an agent integration changed before updating; placeholder is the file path"
            ))
        }
        let install = expected == .missing
        let manager = FileManager.default
        if install {
            guard !bundle.path.hasPrefix("/Volumes/"), !bundle.path.contains("/AppTranslocation/") else {
                throw Failure(String(
                    localized: "Move the app to Applications and reopen it first.",
                    comment: "Error when installing agent integrations from a disk image or translocated app"
                ))
            }
            guard manager.isExecutableFile(atPath: executable.path) else {
                throw Failure(String(
                    localized: "The bundled CLI is missing. Reinstall the app.",
                    comment: "Error when the bundled portfox CLI executable is missing"
                ))
            }
        }
        if item.isServer {
            try updateServer(item, install: install, manage: manage)
        } else if install {
            if item != .cli, !manager.fileExists(atPath: target(item).appendingPathComponent("SKILL.md").path) {
                throw Failure(String(
                    localized: "The bundled skill is missing. Reinstall the app.",
                    comment: "Error when the bundled agent skill files are missing"
                ))
            }
            try manager.createDirectory(at: path(item).deletingLastPathComponent(), withIntermediateDirectories: true)
            try manager.createSymbolicLink(at: path(item), withDestinationURL: target(item))
        } else if unlink(path(item).path) != 0 {
            throw Failure(String(
                localized: "Could not remove the link at \(location(item)). Check its permissions.",
                comment: "Error when removing an agent integration symlink fails; placeholder is the file path"
            ))
        }
        let requested: State = item.isServer ? (manage ? .management : .readOnly) : .linked
        guard try inspect(item) == (install ? requested : .missing) else {
            throw Failure(String(
                localized: "Could not verify the change. Inspect \(location(item)) before retrying.",
                comment: "Error when verifying an agent integration change fails; placeholder is the file path"
            ))
        }
    }

    public func test(manage: Bool) throws {
        let args = manage ? ["mcp", "--manage", "--check"] : ["mcp", "--check"]
        _ = try run(executable, args)
    }
}
