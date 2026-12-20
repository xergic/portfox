import KeyboardShortcuts
import PortfoxKit
import SwiftUI

@main
struct PortfoxApp: App {
    @State private var state = AppState()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Portfox", id: WindowPresenter.dashboardSceneID) {
            DashboardView()
                .environment(state)
                .frame(minWidth: 900, minHeight: 620)
        }
        .defaultSize(width: Theme.Metrics.dashboardWidth, height: Theme.Metrics.dashboardHeight)
        .defaultPosition(.center)
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
        .defaultLaunchBehavior(.suppressed)
        .onChange(of: delegate.isReady, initial: true) {
            guard delegate.isReady else { return }
            if let request = SnapshotRenderer.request {
                Task { await SnapshotRenderer.run(request, state: state) }
                return
            }
            Updater.shared.start()
            WindowPresenter.install(state: state, openWindow: openWindow)
            KeyboardShortcuts.onKeyUp(for: .togglePopover) {
                WindowPresenter.togglePopover()
            }
        }
        .onChange(of: state.showsMenuBarCount ? state.serviceCount : 0) { _, count in
            WindowPresenter.setCount(count)
        }
        .onChange(of: state.notifier.dashboardRequests) {
            WindowPresenter.showDashboard()
        }
        .commands {
            TextEditingCommands()
            CommandGroup(replacing: .appInfo) {
                Button("About Portfox") {
                    state.presentedSheet = .about
                    WindowPresenter.showDashboard()
                }
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    state.presentedSheet = .preferences
                    WindowPresenter.showDashboard()
                }
                .keyboardShortcut(",")
            }
            CommandGroup(replacing: .appTermination) {
                Button("Quit Portfox") { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut("q")
            }
            // SwiftUI adds Close for a WindowGroup but not for a single Window.
            CommandGroup(after: .windowSize) {
                Button("Close") { NSApp.keyWindow?.performClose(nil) }
                    .keyboardShortcut("w")
            }
        }
        .restorationBehavior(.disabled)
    }
}

@MainActor
@Observable
final class AppDelegate: NSObject, NSApplicationDelegate {
    var isReady = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        isReady = true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        WindowPresenter.showDashboard()
        return false
    }

    /// Closing the dashboard must never quit a menu bar app.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
