import Foundation
import PortfoxKit

/// Bringing a service back after stopping it.
///
/// An extension in its own file, because `AppState` had grown past what one file
/// should hold. The relaunch itself lives in `RelaunchCommand`; this is only the
/// order of operations around it.
@MainActor
extension AppState {

    /// Stops the service, then hands its own command line to a terminal.
    ///
    /// The relaunch is built before anything is signalled. Stopping a server and
    /// only then discovering it cannot be brought back is the one outcome worth
    /// designing away.
    func restart(_ service: RunningService) async {
        guard let terminal = relaunchTerminal(for: service), let command = relaunchCommand(for: service) else { return }

        arrivals.expectReturn(of: service)
        markStopping(service)
        defer { clearBusy(service) }

        let tree = await repository.processTree()
        let outcome = await controller.stop(service, tree: tree)
        let problem = record(outcome, for: service)

        // Never relaunch onto a port that is still held. Two servers fighting over
        // one socket is a worse afternoon than a restart that did not happen.
        guard outcome.didStop else {
            await refresh(.afterAction)
            report(problem ?? String(
                localized: "\(service.displayName) did not stop, so it was not restarted.",
                comment: "Error banner when restarting a service fails because it did not stop; placeholder is the service name"
            ))
            return
        }

        let launchProblem = await launch(command, for: service, in: terminal)
        await refresh(.afterAction)
        if let message = launchProblem ?? problem { report(message) }
    }

    /// Relaunches a service that already died, from the argv it was last seen
    /// with. Unlike `restart` there is nothing to stop first.
    ///
    /// The banner can be answered long after it was posted, so the machine is
    /// read again first. A second copy beside one the user already brought back
    /// would quietly take the next free port.
    func startAgain(_ service: RunningService) async {
        guard let terminal = relaunchTerminal(for: service), let command = relaunchCommand(for: service) else { return }
        await refresh(.afterAction)
        guard !isRunningAgain(service) else {
            report(String(
                localized: "\(service.displayName) is already running again, so Portfox did not start a second copy.",
                comment: "Error banner when Start Again is clicked for a service that is already running; placeholder is the service name"
            ))
            return
        }
        arrivals.expectReturn(of: service)
        if let problem = await launch(command, for: service, in: terminal) { report(problem) }
    }

    /// Returns what went wrong, for the caller to report after its refresh. A
    /// successful refresh clears `lastError`, so reporting here would be lost.
    private func launch(_ command: RelaunchCommand, for service: RunningService, in terminal: ExternalApp) async -> String? {
        do {
            try await RelaunchRunner.run(command, named: service.project?.name ?? service.displayName, in: terminal)
            Telemetry.send(.serviceRestarted(service))
            return nil
        } catch {
            return String(
                localized: "\(service.displayName) could not be started again. \(error.localizedDescription)",
                comment: "Error banner when relaunching a service fails; placeholders are service name and system error"
            )
        }
    }

    private func relaunchTerminal(for service: RunningService) -> ExternalApp? {
        guard let terminal = terminalApp, terminal.runsHandedOverScript else {
            if let terminal = terminalApp {
                report(String(
                    localized: "\(terminal.name) cannot be asked to run a command, so Portfox cannot restart \(service.displayName).",
                    comment: "Error when terminal cannot run scripts; placeholders are terminal name and service name"
                ))
            } else {
                report(String(
                    localized: "This terminal cannot be asked to run a command, so Portfox cannot restart \(service.displayName).",
                    comment: "Error when no supported terminal is configured for restart; placeholder is service name"
                ))
            }
            return nil
        }
        return terminal
    }

    /// For a terminal that cannot be handed a script: stop the service and leave
    /// the command on the pasteboard, so bringing it back is one paste.
    func stopAndCopyCommand(_ service: RunningService) async {
        guard let command = relaunchCommand(for: service) else { return }
        copy(command.clipboardText)
        await stop(service)
    }

    /// Whether a Restart or a Copy Command would have anything to offer, so a
    /// service that cannot come back never shows an item that would only explain
    /// itself after being pressed.
    func canRelaunch(_ service: RunningService) -> Bool {
        if case .success = RelaunchCommand.make(for: service) { return true }
        return false
    }

    private func relaunchCommand(for service: RunningService) -> RelaunchCommand? {
        switch RelaunchCommand.make(for: service) {
        case .success(let command):
            return command
        case .failure(let refusal):
            report(String(
                localized: "Portfox cannot restart \(service.displayName) because \(refusal.reason).",
                comment: "Error when restart is refused; placeholders are service name and RelaunchRefusal.reason"
            ))
            return nil
        }
    }
}
