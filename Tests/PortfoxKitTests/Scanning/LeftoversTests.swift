import Foundation
import Testing
@testable import PortfoxKit

private func process(
    _ pid: pid_t,
    parent: pid_t = 1,
    group: pid_t,
    uid: uid_t = 501,
    executable: String = "/opt/homebrew/bin/node",
    arguments: [String] = [],
    marker: AgentSessionMarker? = AgentSessionMarker(kind: .codex, sessionID: "t1", agentPID: nil),
    started: TimeInterval = 1_000
) -> ProcessSnapshot {
    ProcessSnapshot(
        pid: pid, parentPID: parent, processGroupID: group, uid: uid,
        startTime: Date(timeIntervalSince1970: started), executablePath: executable,
        arguments: arguments, agentSession: marker
    )
}

@Suite("agent leftovers")
struct LeftoversTests {
    @Test("a process launchd adopted after its group leader exited is a candidate")
    func adoptedOrphan() {
        let orphan = process(30, group: 20)
        #expect(Leftovers.isCandidate(orphan, tree: ProcessTree(processes: [orphan]), uid: 501))
    }

    @Test("a group leader, a live group, a parent and another user are not candidates")
    func notCandidates() {
        let leader = process(30, group: 30)
        let shell = process(20, group: 20)
        let grouped = process(31, group: 20)
        let child = process(32, parent: 20, group: 99)
        let foreign = process(33, group: 98, uid: 0)
        let tree = ProcessTree(processes: [leader, shell, grouped, child, foreign])

        for candidate in [leader, grouped, child, foreign] {
            #expect(!Leftovers.isCandidate(candidate, tree: tree, uid: 501))
        }
    }

    @Test("only an agent-marked process outside apps and the system qualifies")
    func markerRules() {
        #expect(Leftovers.marker(of: process(30, group: 20))?.kind == .codex)
        #expect(Leftovers.marker(of: process(30, group: 20, marker: nil)) == nil)
        #expect(Leftovers.marker(of: process(30, group: 20, executable: "/opt/homebrew/bin/codex")) == nil)
        #expect(Leftovers.marker(of: process(30, group: 20, executable: "/bin/zsh")) == nil)
        #expect(Leftovers.marker(of: process(
            30, group: 20, executable: "/Applications/Cursor.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper"
        )) == nil)
        #expect(Leftovers.marker(of: process(30, group: 20, executable: "/usr/bin/caffeinate")) == nil)
    }

    @Test(
        "a runtime is named by the script it runs",
        arguments: [
            (["node", "/repo/node_modules/.bin/vitest", "--watch"], "vitest"),
            (["node", "--inspect", "/repo/scripts/watch.mjs"], "watch"),
            (["python3", "-m", "pytest", "-x"], "pytest"),
            (["node"], "node"),
            (["node", "-e", "setInterval(()=>{},1e4)"], "node"),
        ]
    )
    func commandName(arguments: [String], expected: String) {
        let executable = arguments[0] == "node" ? "/opt/homebrew/bin/node" : "/opt/homebrew/bin/python3"
        #expect(LeftoverProcess.commandName(of: process(30, group: 20, executable: executable, arguments: arguments)) == expected)
    }

    @Test("a framework keeps its name, a generic runtime gives way to its script")
    func displayName() {
        let vitest = process(30, group: 20, arguments: ["node", "/repo/node_modules/.bin/vitest"])
        func leftover(_ type: ServiceType) -> LeftoverProcess {
            LeftoverProcess(root: vitest, origin: .agent(.codex), type: type, project: nil, pids: [30])
        }
        #expect(leftover(.node).displayName == "vitest")
        #expect(leftover(.unknown).displayName == "vitest")
        #expect(leftover(.vite).displayName == "Vite")
    }

    @Test("ended sessions come first, then the newest")
    func ordering() {
        func leftover(_ pid: pid_t, ended: Bool, started: TimeInterval) -> LeftoverProcess {
            LeftoverProcess(
                root: process(pid, group: 1, started: started), origin: ended ? .agentEnded(.codex) : .agent(.codex),
                type: .unknown, project: nil, pids: [pid]
            )
        }
        let sorted = Leftovers.sorted([
            leftover(1, ended: false, started: 3_000), leftover(2, ended: true, started: 1_000),
            leftover(3, ended: true, started: 2_000)
        ])
        #expect(sorted.map(\.root.pid) == [3, 2, 1])
    }

    @Test("Stop refuses a leftover whose subtree has started listening, before any signal")
    func stopRefusesListener() async throws {
        let me = try #require(ProcessInspector().snapshot(pid: getpid()))
        let leftover = LeftoverProcess(root: me, origin: .agent(.codex), type: .unknown, project: nil, pids: [me.pid])
        let outcome = await ProcessController().stop(leftover, listeners: [me.pid])
        #expect(outcome == .refused(reason: "process that now listens on a port"))
    }
}
