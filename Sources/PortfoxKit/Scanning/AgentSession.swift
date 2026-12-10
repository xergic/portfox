import Foundation

/// The agent session a process was started from, read from the variables the
/// agent puts in the environment of everything it runs. It outlives the agent,
/// which is how a server can say its session ended rather than just "orphaned".
public struct AgentSessionMarker: Hashable, Codable, Sendable {
    public let kind: AgentKind
    /// Nil for the agents that mark their children without naming the session.
    public let sessionID: String?
    /// Claude Code's own pid. No other agent records one.
    public let agentPID: pid_t?

    public init(kind: AgentKind, sessionID: String?, agentPID: pid_t?) {
        self.kind = kind
        self.sessionID = sessionID
        self.agentPID = agentPID
    }

    /// An agent started from another inherits the outer one's variables and
    /// adds its own, so the order decides who gets the server. Claude Code is
    /// last because it is the usual outer agent: Codex, OpenCode and the rest
    /// are run from it far more often than it is run from them. Every flag must
    /// be exactly `1`: `GROK_AGENT` also names an agent definition in a user's
    /// own shell, and only Grok's terminals set it to `1`. Each variable was
    /// read from a real child of that agent, except `GEMINI_CLI` and
    /// `CURSOR_AGENT`, which come from the vendors' documentation.
    private struct Flag {
        let name: Substring
        let kind: AgentKind
        let session: Substring?
    }

    private static let flagged = [
        Flag(name: "GROK_AGENT", kind: .grokBuild, session: "GROK_SESSION_ID"),
        Flag(name: "ANTIGRAVITY_AGENT", kind: .antigravity, session: "ANTIGRAVITY_CONVERSATION_ID"),
        Flag(name: "OPENCODE", kind: .openCode, session: "OPENCODE_SESSION_ID"),
        Flag(name: "GEMINI_CLI", kind: .geminiCLI, session: nil),
        Flag(name: "CURSOR_AGENT", kind: .cursor, session: nil),
    ]

    init?(environment entries: [String]) {
        var values: [Substring: Substring] = [:]
        for entry in entries {
            guard let equals = entry.firstIndex(of: "=") else { continue }
            values[entry[..<equals]] = entry[entry.index(after: equals)...]
        }
        func value(_ key: Substring) -> String? {
            values[key].flatMap { $0.isEmpty ? nil : String($0) }
        }

        if let thread = value("CODEX_THREAD_ID") {
            self.init(kind: .codex, sessionID: thread, agentPID: nil)
        } else if let flagged = Self.flagged.first(where: { values[$0.name] == "1" }) {
            self.init(kind: flagged.kind, sessionID: flagged.session.flatMap(value), agentPID: nil)
        } else if values["CLAUDECODE"] == "1", let session = value("CLAUDE_CODE_SESSION_ID") {
            self.init(kind: .claudeCode, sessionID: session, agentPID: value("CLAUDE_PID").flatMap { pid_t($0) })
        } else {
            return nil
        }
    }
}

/// A session's title, from the agents' own files. Neither format is documented,
/// so anything unexpected is nil rather than an error.
public struct AgentSessionTitles: Sendable {
    /// Claude Code appends a new `ai-title` line as the title changes, and a
    /// session file can run to hundreds of megabytes.
    static let tailBytes: UInt64 = 2 << 20

    private let home: URL

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = home
    }

    public func title(for marker: AgentSessionMarker) -> String? {
        guard let session = marker.sessionID else { return nil }
        switch marker.kind {
        case .claudeCode: return claudeTitle(sessionID: session)
        case .codex: return codexTitle(threadID: session)
        case .antigravity, .openCode, .geminiCLI, .cursor, .grokBuild: return nil
        }
    }

    private func claudeTitle(sessionID: String) -> String? {
        let projects = home.appendingPathComponent(".claude/projects")
        guard let folders = try? FileManager.default.contentsOfDirectory(atPath: projects.path) else { return nil }
        for folder in folders {
            let file = projects.appendingPathComponent(folder).appendingPathComponent("\(sessionID).jsonl")
            guard FileManager.default.fileExists(atPath: file.path) else { continue }
            return lastValue(in: tail(of: file), key: "aiTitle") { $0.contains("\"ai-title\"") }
        }
        return nil
    }

    private func codexTitle(threadID: String) -> String? {
        let index = home.appendingPathComponent(".codex/session_index.jsonl")
        guard let data = FileManager.default.contents(atPath: index.path) else { return nil }
        return lastValue(in: data, key: "thread_name") { line in
            line.contains(threadID) && (Self.object(line)?["id"] as? String) == threadID
        }
    }

    private func tail(of file: URL) -> Data {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return Data() }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > Self.tailBytes ? size - Self.tailBytes : 0)
        return (try? handle.readToEnd()) ?? Data()
    }

    private func lastValue(in data: Data, key: String, where matches: (String) -> Bool) -> String? {
        let lines = String(decoding: data, as: UTF8.self).split(separator: "\n")
        for line in lines.reversed() {
            let text = String(line)
            guard matches(text), let value = Self.object(text)?[key] as? String, !value.isEmpty else { continue }
            return value
        }
        return nil
    }

    private static func object(_ line: String) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
    }
}
