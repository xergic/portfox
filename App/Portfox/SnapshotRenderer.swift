import AppKit
import SwiftUI

/// Renders a surface to a PNG and exits. Lets the design be checked against the
/// reference screenshots without Screen Recording permission, and without
/// hand-driving the menu bar.
///
/// Usage: `Portfox --snapshot out.png [--hover] [--arrived] [--light] [--demo] [--freed] [--update]`, `--snapshot-dashboard out.png`,
/// `--snapshot-prefs out.png`, `--snapshot-ignored out.png` or
/// `--snapshot-about out.png`.
@MainActor
enum SnapshotRenderer {
    enum Surface: String, CaseIterable {
        case popover = "--snapshot"
        case dashboard = "--snapshot-dashboard"
        case preferences = "--snapshot-prefs"
        case ignored = "--snapshot-ignored"
        case about = "--snapshot-about"
    }

    struct Request {
        let surface: Surface
        let path: String
    }

    static var request: Request? {
        let arguments = CommandLine.arguments
        for surface in Surface.allCases {
            guard let index = arguments.firstIndex(of: surface.rawValue), index + 1 < arguments.count else { continue }
            return Request(surface: surface, path: arguments[index + 1])
        }
        return nil
    }

    /// Any snapshot flag at all, so the presenter knows not to open a real window.
    static var requestedPath: String? { request?.path }

    static func run(_ request: Request, state: AppState) async {
        if CommandLine.arguments.contains("--light") { state.appearance.force(.light) }
        if CommandLine.arguments.contains("--update") { Updater.shared.previewBanner(version: "9.9.0") }
        if CommandLine.arguments.contains("--demo") {
            // Nothing may suspend between adopting the fixture and rendering it. The
            // scan `AppState.init` started is still in flight and would replace it.
            state.adoptFixture(SnapshotFixture.result())
            if CommandLine.arguments.contains("--freed") { state.freedMemory.add(987_000_000) }
        } else {
            // The surface has to announce itself the way a real window does, or the
            // state it renders is the state Portfox keeps while nothing is on screen.
            switch request.surface {
            case .popover: state.popoverDidAppear()
            case .dashboard: state.dashboardDidAppear()
            case .preferences, .ignored, .about: break
            }
            await state.refresh()
        }

        // Not threaded down as a parameter the way `--hover` is. Forcing hover on
        // every row is what you want for hover, but a wall of green says nothing
        // about how one arrived row reads among ordinary ones, which is the only
        // question the wash has to answer.
        if CommandLine.arguments.contains("--arrived"), let first = state.firstServiceID {
            state.arrivals.force(first)
        }

        let content = content(for: request.surface, state: state)
        let appearance = state.appearance.nsAppearance ?? .currentDrawing()
        var rendered: NSImage?
        appearance.performAsCurrentDrawingAppearance {
            if request.surface == .preferences {
                rendered = renderSettings(content, appearance: appearance)
            } else {
                let renderer = ImageRenderer(content: content)
                renderer.scale = 2
                rendered = renderer.nsImage
            }
        }

        guard let image = rendered,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:])
        else {
            FileHandle.standardError.write(Data("snapshot failed to render\n".utf8))
            exit(1)
        }

        do {
            try png.write(to: URL(fileURLWithPath: request.path))
            print("wrote \(request.path)")
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("snapshot failed to write: \(error)\n".utf8))
            exit(1)
        }
    }

    /// Native switches, segmented pickers and shortcut recorders need an AppKit
    /// drawing context. The hosting window stays offscreen for the entire capture.
    private static func renderSettings(_ content: some View, appearance: NSAppearance) -> NSImage? {
        let view = NSHostingView(rootView: content)
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = appearance
        window.contentView = view
        window.setContentSize(view.fittingSize)
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let image = NSImage(size: view.bounds.size)
        image.addRepresentation(bitmap)
        return image
    }

    /// Render any category without changing persisted settings.
    private static var preferencesCategory: PreferencesCategory {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--preferences-category"),
              index + 1 < arguments.count,
              let category = PreferencesCategory(rawValue: arguments[index + 1]) else { return .general }
        return category
    }

    /// `preferredColorScheme` is a scene preference and does nothing here, so
    /// every surface carries `themedSurface` the way `MenuView` already does.
    /// `.dashboard` hosts `DashboardContent` directly, bypassing the
    /// `DashboardView` that normally wears it, so it applies its own.
    @ViewBuilder
    private static func content(for surface: Surface, state: AppState) -> some View {
        let forcesHover = CommandLine.arguments.contains("--hover")

        switch surface {
        case .popover:
            MenuView(forcesHover: forcesHover, scrolls: false)
                .environment(state)
                .frame(width: Theme.Metrics.popoverWidth)
        case .dashboard:
            DashboardContent(dashboard: DashboardState(), scrolls: false, forcesHover: forcesHover)
                .environment(state)
                // The non-scrolling snapshot must fit the entire process tree.
                .frame(width: Theme.Metrics.dashboardWidth)
                .frame(minHeight: Theme.Metrics.dashboardHeight)
                .background(Theme.background)
                .themedSurface(state.appearance.colorScheme)
        case .preferences:
            PreferencesSheet(category: preferencesCategory, scrolls: false)
                .environment(state)
        case .ignored:
            PreferencesSheet(page: .ignored, scrolls: false)
                .environment(state)
        case .about:
            AboutSheet()
                .environment(state)
        }
    }
}
