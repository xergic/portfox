import Foundation
import Testing
@testable import portfox
@testable import PortfoxKit

struct PortfoxCLITests {
    @Test func parsesAutomationArgumentsAndRequiresConfirmation() throws {
        #expect(try CLIRequest(arguments: ["--json"]) == .list)
        #expect(try CLIRequest(arguments: ["find", "--cwd", "/tmp/work tree", "--json"]) == .find(path: "/tmp/work tree"))
        #expect(try CLIRequest(arguments: ["stop", "3100", "--confirm", "--expect-identity", "identity"]) ==
                .stop(port: 3100, expectedIdentity: "identity"))
        #expect(throws: CLIError.self) { try CLIRequest(arguments: ["stop", "3100"]) }
        #expect(throws: CLIError.self) { try CLIRequest(arguments: ["inspect", "65536"]) }
    }

    @Test func keepsLinkedWorktreesSeparate() throws {
        let tree = TempTree()
        defer { tree.cleanUp() }
        let first = tree.makeDirectory("shop")
        let nested = tree.makeDirectory("shop/packages/web")
        let second = tree.makeDirectory("shop-linked")
        tree.makeDirectory("shop/.git")
        tree.write("gitdir: ../shop/.git/worktrees/shop-linked", at: "shop-linked/.git")
        let checkout = try Checkout(nested.path)

        #expect(checkout.contains(service(root: first)))
        #expect(!checkout.contains(service(root: second)))
    }

    @Test func refusesAnotherOwnerEvenWhenUnclassified() throws {
        let url = URL(fileURLWithPath: "/tmp/project")
        let app = service(root: url)
        let other = ListeningSocket(pid: 54, port: app.port, host: "::1", family: .ipv6)

        #expect(try ServiceStop.candidate(port: app.port, result: scan(app)).id == app.id)
        #expect(throws: CLIError.self) {
            try ServiceStop.candidate(port: app.port, result: scan(app, additional: [other]))
        }
    }

    @Test func refusesInfrastructureEvenWithAProject() {
        let url = URL(fileURLWithPath: "/tmp/project")
        let app = service(root: url, classification: .infrastructure)
        #expect(throws: CLIError.self) { try ServiceStop.candidate(port: app.port, result: scan(app)) }
    }

    private func service(root: URL, classification: ServiceClass = .developmentService) -> RunningService {
        makeService(
            port: 3100,
            project: makeSnapshot(root: root, name: "shop", rootKind: .git),
            pid: 53,
            detection: DetectionResult(type: .nextJS, score: 100, confidence: 1, evidence: []),
            classification: classification
        )
    }

    private func scan(_ service: RunningService, additional: [ListeningSocket] = []) -> ScanResult {
        ScanResult(services: [service], groups: [], standalone: [], allSockets: service.sockets + additional, hidden: [])
    }
}
