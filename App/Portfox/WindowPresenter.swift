import AppKit
import SwiftUI

@MainActor
final class WindowPresenter: NSObject, NSPopoverDelegate {
    static let dashboardSceneID = "dashboard"
    private static let shared = WindowPresenter()
    private let popover = NSPopover()
    private var item: NSStatusItem?
    private weak var state: AppState?
    private var openWindow: OpenWindowAction?
    private weak var dashboard: NSWindow?
    private var previousApp: NSRunningApplication?

    static func install(state: AppState, openWindow: OpenWindowAction) {
        guard shared.item == nil else { return }
        shared.state = state
        shared.openWindow = openWindow
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        shared.item = item
        item.button?.image = glyph
        item.button?.imagePosition = .imageLeading
        item.button?.setAccessibilityLabel("Portfox")
        item.button?.target = shared
        item.button?.action = #selector(toggle)
        setCount(state.showsMenuBarCount ? state.serviceCount : 0)

        shared.popover.behavior = .transient
        shared.popover.delegate = shared
        shared.popover.animates = false
    }

    static func setCount(_ count: Int) {
        shared.item?.button?.title = count > 0 ? " " + String(count) : ""
    }

    static func togglePopover() { shared.toggle() }

    @objc private func toggle() {
        guard let button = item?.button, let state else { return }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        // A fresh host resets focus and restarts the menu's appearance tasks on each opening.
        let menu = MenuView().environment(state)
        let host = NSHostingController(rootView: menu)
        host.sizingOptions = [.preferredContentSize, .intrinsicContentSize]
        popover.contentViewController = host
        host.view.appearance = state.appearance.nsAppearance
        previousApp = NSApp.isActive ? nil : NSWorkspace.shared.frontmostApplication
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        guard popover.isShown else {
            popover.contentViewController = nil
            previousApp = nil
            return
        }
        button.highlight(true)
        // Choose the popover before activating so a background dashboard
        // is not the activation target when the user only wants the menu.
        host.view.window?.makeKey()
        NSApp.activate()
    }

    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
        item?.button?.highlight(false)
        // Escape dismisses the menu without activating another app. Give the
        // previous editor its keyboard back, but never override a click elsewhere.
        if NSApp.currentEvent?.type == .keyDown, NSApp.currentEvent?.keyCode == 53,
           NSApp.isActive, let previousApp {
            NSApp.yieldActivation(to: previousApp)
            previousApp.activate()
        }
        previousApp = nil
    }

    static func showDashboard() {
        guard let openWindow = shared.openWindow else { return }
        shared.previousApp = nil
        if shared.popover.isShown { shared.popover.close() }
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApp.activate()
        if let window = shared.dashboard, window.isVisible || window.isMiniaturized {
            bringForward(window)
            return
        }
        openWindow(id: dashboardSceneID)
        if let window = shared.dashboard { bringForward(window) }
    }

    static func attach(_ window: NSWindow) {
        guard shared.dashboard !== window else { return }
        if let previous = shared.dashboard {
            NotificationCenter.default.removeObserver(shared, name: NSWindow.willCloseNotification, object: previous)
        }
        shared.dashboard = window
        NotificationCenter.default.addObserver(
            shared, selector: #selector(dashboardClosed), name: NSWindow.willCloseNotification, object: window
        )
        bringForward(window)
    }

    private static func bringForward(_ window: NSWindow) {
        if window.isMiniaturized { window.deminiaturize(nil) }
        if NSApp.isHidden { NSApp.unhide(nil) }
        window.makeKeyAndOrderFront(nil)
        window.attachedSheet?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    @objc private func dashboardClosed(_ notification: Notification) {
        // A single SwiftUI Window can reuse its NSWindow without another
        // viewDidMoveToWindow. Keep observing it across close and reopen.
        NSApp.setActivationPolicy(.accessory)
    }

    private static let glyph: NSImage = {
        let image = NSImage(size: NSSize(width: 8, height: 17), flipped: false) { rect in
            let dot: CGFloat = 3.6
            for y: CGFloat in [3.2, 10.2] {
                NSBezierPath(ovalIn: NSRect(x: (rect.width - dot) / 2, y: y, width: dot, height: dot)).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }()
}

/// SwiftUI may not update the representable again after attaching it to a window.
struct WindowAccessor: NSViewRepresentable {
    let onAttach: (NSWindow) -> Void

    func makeNSView(context: Context) -> Accessor {
        let view = Accessor()
        view.onAttach = onAttach
        return view
    }

    func updateNSView(_ view: Accessor, context: Context) {
        view.onAttach = onAttach
    }

    final class Accessor: NSView {
        var onAttach: ((NSWindow) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window === window else { return }
                onAttach?(window)
            }
        }
    }
}
