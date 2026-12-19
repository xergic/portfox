import Foundation
import Testing
@testable import PortfoxKit

@Suite("Agent integration setup")
struct AgentSetupTests {
    private let files = FileManager.default

    private func fixture(_ check: (AgentSetup) throws -> Void) throws {
        let home = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let bundle = home.appendingPathComponent("Test App.app")
        let setup = AgentSetup(name: "portfox", bundle: bundle, home: home, environment: ["HOME": home.path])
        defer { try? files.removeItem(at: home) }
        try files.createDirectory(at: setup.executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.createSymbolicLink(atPath: setup.executable.path, withDestinationPath: "/usr/bin/true")
        let skill = setup.target(.agentsSkill)
        try files.createDirectory(at: skill, withIntermediateDirectories: true)
        try Data().write(to: skill.appendingPathComponent("SKILL.md"))
        try check(setup)
    }

    @Test("Links round trip without overwriting existing files or dangling links")
    func links() throws {
        try fixture { setup in
            for item in AgentSetup.Item.allCases where !item.isServer {
                try setup.update(item, from: .missing)
                #expect(setup.status(item) == .linked)
                try setup.update(item, from: .linked)
                #expect(setup.status(item) == .missing)
                try files.createSymbolicLink(atPath: setup.path(item).path, withDestinationPath: "/does-not-exist")
                #expect(setup.status(item) == .conflict)
                #expect(throws: (any Error).self) { try setup.update(item, from: .linked) }
                #expect(try files.destinationOfSymbolicLink(atPath: setup.path(item).path) == "/does-not-exist")
            }
        }
    }

    @Test("An empty client response cannot authorize overwriting a registration")
    func emptyClientOutput() throws {
        try fixture { setup in
            let bin = setup.home.appendingPathComponent(".local/bin")
            try files.createDirectory(at: bin, withIntermediateDirectories: true)
            try files.createSymbolicLink(atPath: bin.appendingPathComponent("codex").path, withDestinationPath: "/usr/bin/true")
            #expect(throws: (any Error).self) { try setup.update(.codex, from: .missing) }
        }
    }

    @Test("Cursor preserves other servers, refuses changed entries and defaults to read-only")
    func cursor() throws {
        try fixture { setup in
            let path = setup.path(.cursor)
            try setup.update(.cursor, from: .missing)
            #expect(setup.status(.cursor) == .readOnly)
            #expect(throws: (any Error).self) { try setup.update(.cursor, from: .management) }
            try setup.update(.cursor, from: .readOnly)
            let other = #"{"mcpServers":{"other":{"command":"another"}},"inputs":[1]}"#
            try Data(other.utf8).write(to: path)
            try setup.update(.cursor, from: .missing, manage: true)
            #expect(setup.status(.cursor) == .management)
            try setup.update(.cursor, from: .management)
            let original = try JSONSerialization.jsonObject(with: Data(other.utf8)) as? NSDictionary
            let updated = try JSONSerialization.jsonObject(with: Data(contentsOf: path)) as? NSDictionary
            #expect(original == updated)
            for conflict in ["broken", #"{"mcpServers":{"portfox":{"command":"custom"}}}"#] {
                let content = Data(conflict.utf8)
                try content.write(to: path)
                #expect(throws: (any Error).self) { try setup.update(.cursor, from: .missing) }
                #expect(try Data(contentsOf: path) == content)
            }
        }
    }
}
