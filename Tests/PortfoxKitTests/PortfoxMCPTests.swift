import Testing
@testable import portfox

struct PortfoxMCPTests {
    @Test("Portfox MCP refuses ambiguous or unconfirmed requests")
    func arguments() throws {
        #expect(throws: CLIError.self) { try PortfoxTool.find.request(["path": "relative"]) }
        #expect(throws: CLIError.self) { try PortfoxTool.list.request(["extra": true]) }
        #expect(throws: CLIError.self) { try PortfoxTool.inspect.request(["port": -1]) }
        #expect(throws: CLIError.self) { try PortfoxTool.stop.request(["port": 3000, "identity": "id", "confirm": false]) }
        #expect(throws: CLIError.self) { try PortfoxTool.stop.request(["port": 3000, "confirm": true]) }
        let request = try PortfoxTool.stop.request(["port": 3000, "identity": "id", "confirm": true])
        #expect(request == .stop(port: 3000, expectedIdentity: "id"))
    }
}
