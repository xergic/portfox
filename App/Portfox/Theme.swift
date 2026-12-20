import AppKit
import SwiftUI

/// Use semantic window colours for chrome and distinct tints for process roles.
enum Theme {
    /// The working surface behind detail content and sheets.
    static let background = Color(nsColor: .textBackgroundColor)
    /// Quiet chrome separates navigation from the working surface without a heavy border.
    static let toolbarBackground = Color(nsColor: .windowBackgroundColor)
    static let sidebarBackground = Color(nsColor: .windowBackgroundColor)
    static let sidebarSelection = Color(nsColor: .unemphasizedSelectedContentBackgroundColor)
    static let controlFill = Color(nsColor: .quaternarySystemFill)
    /// One step up from `background`: a contained element such as a fact table.
    static let card = Color(nsColor: .quaternarySystemFill)
    static let cardHover = Color(nsColor: .tertiarySystemFill)
    static let separator = dynamic(dark: srgb(1, 1, 1, 0.07), light: srgb(0, 0, 0, 0.08))
    static let border = dynamic(dark: srgb(1, 1, 1, 0.10), light: srgb(0, 0, 0, 0.12))

    static let primaryText = Color(nsColor: .labelColor)
    static let secondaryText = Color(nsColor: .secondaryLabelColor)
    static let tertiaryText = dynamic(dark: srgb(0.396, 0.396, 0.427), light: srgb(0.557, 0.557, 0.588))

    static let accent = Color(nsColor: .controlAccentColor)
    static let accentText = Color(nsColor: .controlAccentColor)
    static let onAccent = Color.white
    static let success = dynamic(dark: successDark, light: successLight)
    static let danger = dynamic(dark: srgb(0.937, 0.267, 0.267), light: srgb(0.784, 0.110, 0.110))

    static let pill = dynamic(dark: srgb(0.165, 0.165, 0.176), light: srgb(0.941, 0.941, 0.953))

    /// What a process is doing in a service's tree, matching `ProcessRole`.
    static let roleBoundary = dynamic(dark: srgb(0.694, 0.549, 0.973), light: srgb(0.486, 0.227, 0.929))
    static let roleWrapper = dynamic(dark: srgb(0.965, 0.694, 0.290), light: srgb(0.706, 0.325, 0.035))
    static let roleService = success
    /// A process nothing will stop on its own. Yellower than `roleWrapper`, so
    /// an orphan never reads as a process role.
    static let warning = dynamic(dark: srgb(0.984, 0.749, 0.141), light: srgb(0.631, 0.384, 0.027))

    /// The listening process's row in the tree, a wash of `roleService` over the
    /// card. Alpha over near-black and alpha over white do not read the same: 6%
    /// separates the row in dark and is invisible in light, so light gets more.
    static let listenerRow = dynamic(
        dark: successDark.withAlphaComponent(0.06),
        light: successLight.withAlphaComponent(0.10)
    )
    static let listenerBorder = dynamic(
        dark: successDark.withAlphaComponent(0.45),
        light: successLight.withAlphaComponent(0.55)
    )

    static let selection = Color(nsColor: .selectedContentBackgroundColor)
    static let selectedRow = Color.accentColor.opacity(0.16)

    /// A row that appeared since the previous scan, washed for a few seconds.
    /// Same asymmetry as `listenerRow` and for the same measured reason: alpha
    /// over near-black and alpha over white do not read the same, so light gets
    /// more. Much stronger than `listenerRow`, because the fill is the whole
    /// effect: the arrival carries no border, so nothing else marks the row, and
    /// it still has to stay legible over `cardHover` when the pointer is on it.
    static let arrivalRow = dynamic(
        dark: successDark.withAlphaComponent(0.26),
        light: successLight.withAlphaComponent(0.28)
    )

    /// Path values in the metadata card, so the executable and the working
    /// directory are told apart without reading their labels.
    static let pathExecutable = roleWrapper
    static let pathDirectory = dynamic(dark: srgb(0.376, 0.647, 0.980), light: srgb(0.146, 0.388, 0.922))

    private static let successDark = srgb(0.133, 0.773, 0.369)
    private static let successLight = srgb(0.016, 0.471, 0.341)

    /// Resolved at draw time, never at read time, so a token can stay a
    /// `static let` and SwiftUI still repaints it when the appearance moves.
    private static func dynamic(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }

    private static func srgb(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double = 1) -> NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    enum Metrics {
        static let popoverWidth: CGFloat = 385
        static let maximumListHeight: CGFloat = 460
        static let cardRadius: CGFloat = 10
        /// The hover and selection fill of a flat row.
        static let rowRadius: CGFloat = 8
        static let searchHeight: CGFloat = 28
        /// Bordered controls: action buttons and the segmented filter.
        static let controlRadius: CGFloat = 8
        static let buttonHeight: CGFloat = 26
        static let badgeRadius: CGFloat = 3
        static let rowPaddingH: CGFloat = 12
        /// A flat list row. Narrower than `rowPaddingH`, so the row's text lines
        /// up with the header while its hover fill still has room to show.
        static let listRowPaddingH: CGFloat = 8
        static let listRowPaddingV: CGFloat = 6
        static let compactRowPaddingV: CGFloat = 6

        static func rowPaddingV(compact: Bool) -> CGFloat { compact ? compactRowPaddingV : listRowPaddingV }
        static func rowIcon(compact: Bool) -> CGFloat { compact ? serviceIconCompact : serviceIcon }
        /// The list's own inset from the window edge, so the fill clears it.
        static let listInset: CGFloat = 6
        /// Where a row's text starts. Headers, search and footers line up on it.
        static let contentInset: CGFloat = listInset + listRowPaddingH
        static let groupHeaderInsets = EdgeInsets(top: 6, leading: listRowPaddingH, bottom: 4, trailing: listRowPaddingH)
        /// Hover actions sit a little outside the text edge, so their glyphs and
        /// not their hit areas line up with the path they cover.
        static let headerActionsInset: CGFloat = listRowPaddingH - 4
        /// The label column of a detail card, wide enough for "Working directory".
        static let factLabelWidth: CGFloat = 118
        static let treeIndent: CGFloat = 18
        static let serviceIcon: CGFloat = 18
        static let serviceIconCompact: CGFloat = 14
        /// Beside a service name on the bottom line of a project-first cell.
        static let serviceIconSmall: CGFloat = 13
        /// The least of a project path a long project name may leave, so the
        /// last folder still reads as "…/wishfox-api".
        static let pathMinWidth: CGFloat = 96
        static let statusPillWidth: CGFloat = 38
        /// Wide enough for "100%" in `portCaption` with monospaced digits.
        static let cpuLabelWidth: CGFloat = 28
        static let projectIcon: CGFloat = 16

        /// The icon buttons beside the app name, in the popover and the dashboard.
        static let headerButtonSize: CGFloat = 28
        static let headerSymbolSize: CGFloat = 12
        static let dashboardWidth: CGFloat = 1180
        static let dashboardHeight: CGFloat = 820
        static let sidebarWidth: CGFloat = 206
    }
}

extension Font {
    /// JetBrains Mono, bundled under the SIL Open Font License. Chosen over the
    /// system monospace for its wider, more even digits, which is most of what
    /// this UI shows. The NL cut has no ligatures, so a path never renders an
    /// arrow where it should show two characters.
    static func mono(_ size: CGFloat, _ weight: MonoWeight = .regular) -> Font {
        .custom(weight.postScriptName, size: size)
    }

    enum MonoWeight {
        case regular
        case medium
        case semibold

        var postScriptName: String {
            switch self {
            case .regular: "JetBrainsMonoNL-Regular"
            case .medium: "JetBrainsMonoNL-Medium"
            case .semibold: "JetBrainsMonoNL-SemiBold"
            }
        }
    }

    static let portName = Font.system(size: 13, weight: .semibold)
    static let portSubtitle = Font.system(size: 11.5)
    static let portPort = Font.system(size: 13, weight: .semibold).monospacedDigit()
    static let portSectionLabel = Font.system(size: 12, weight: .medium)
    static let portGroupLabel = Font.system(size: 12, weight: .semibold)
    /// Proportional secondary text: subtitles, summary labels, fact labels.
    static let portDetail = Font.system(size: 12)
    static let portCaption = Font.system(size: 11)
    static let portBadge = Font.system(size: 9, weight: .bold)
    /// Every version number: services, plugins, projects and Portfox itself.
    static let portVersion = Font.system(size: 11.5)
}

extension View {
    /// Every surface root wears this, and it is the only thing driving the
    /// palette: the tokens resolve against `\.colorScheme`. `preferredColorScheme`
    /// would be the obvious choice and is not usable, because it is a scene
    /// preference and no-ops under `ImageRenderer`.
    func themedSurface(_ scheme: ColorScheme) -> some View {
        environment(\.colorScheme, scheme)
    }

    func groupLabelStyle() -> some View {
        font(.portGroupLabel)
            .foregroundStyle(Theme.secondaryText)
    }
}
