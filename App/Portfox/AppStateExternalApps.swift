import AppKit
import Foundation
import PortfoxKit

/// Pointing another app at a service: the clipboard, an editor, a terminal.
///
/// An extension in its own file, because `AppState` had grown past what one file
/// should hold. Nothing here reads the scan, only the two app preferences.
@MainActor
extension AppState {
    func copyURL(_ service: RunningService) {
        copy(service.browserURL?.absoluteString ?? String(service.port))
    }

    func copy(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }

    var editorApp: ExternalApp? { ExternalApps.editor(id: editorBundleID) }
    var terminalApp: ExternalApp? { ExternalApps.terminal(id: terminalBundleID) }

    /// Restart needs a terminal that runs a script it is handed. Everything else
    /// gets Copy Command, which is honest about what Portfox can actually do.
    var canRestart: Bool { terminalApp?.runsHandedOverScript == true }

    /// An editor opens the repository, so a service deep in a monorepo does not
    /// open as a lone package with no history and no siblings.
    func openInEditor(_ service: RunningService) {
        guard let editor = editorApp else { return }
        guard let directory = service.project?.root ?? service.revealDirectory else { return }
        launch([directory], with: editor)
    }

    /// A terminal opens where the process actually runs, which is the directory
    /// its command expects.
    func openInTerminal(_ service: RunningService) {
        guard let terminal = terminalApp, let directory = service.revealDirectory else { return }
        launch([directory], with: terminal)
    }

    private func launch(_ urls: [URL], with app: ExternalApp) {
        Task {
            do {
                try await ExternalApps.open(urls, with: app)
            } catch {
                report(String(
                    localized: "Could not open \(app.name). \(error.localizedDescription)",
                    comment: "Error banner when launching an external editor or terminal fails; placeholders are app name and system error"
                ))
            }
        }
    }

    func open(_ service: RunningService) {
        guard let url = service.browserURL else { return }
        NSWorkspace.shared.open(url)
    }

    func reveal(_ service: RunningService) {
        guard let directory = service.revealDirectory else { return }
        NSWorkspace.shared.activateFileViewerSelecting([directory])
    }

    func reveal(_ directory: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([directory])
    }
}
