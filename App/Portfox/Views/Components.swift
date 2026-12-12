import PortfoxKit
import SwiftUI

/// The app icon and name, then a summary line and trailing buttons.
/// The popover is too narrow to hold the summary beside the name, so it stacks it.
struct AppHeader<Summary: View, Trailing: View>: View {
    var stacksSummary = false
    @ViewBuilder let summary: () -> Summary
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        if stacksSummary {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) { identity; Spacer(); trailing() }
                // A fixed-size count must never widen the stack and shift the toolbar.
                summary().frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
        } else {
            HStack(spacing: 10) {
                identity
                Spacer(minLength: 16)
                summary().padding(.trailing, 6)
                trailing()
            }
        }
    }

    private var identity: some View {
        HStack(spacing: 8) {
            AppIconView(size: 22)
            Text(AppInfo.name)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)
        }
    }
}

struct ServiceSummary: View {
    let result: ScanResult
    let isPopover: Bool
    private let ungroupedCount: Int

    init(result: ScanResult, isPopover: Bool = false) {
        self.result = result
        self.isPopover = isPopover
        ungroupedCount = result.ungrouped.count
    }

    var body: some View {
        if isPopover {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { categories; details; FreedMemoryLabel() }
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 10) { categories }
                    HStack(spacing: 10) { details; FreedMemoryLabel() }
                }
            }
        } else {
            HStack(spacing: 10) { categories; details }
        }
    }

    /// Groups, standalone, agent tools and ungrouped partition `services`, so the dev count
    /// falls out by subtraction instead of another pass over the groups.
    @ViewBuilder
    private var categories: some View {
        let devServiceCount = result.services.count - result.standalone.count - result.agentTools.count - ungroupedCount
        if devServiceCount > 0 {
            SummaryCount(count: devServiceCount, label: devServiceCount == 1 ? "dev service" : "dev services", dot: Theme.accent)
        }
        if !result.standalone.isEmpty {
            SummaryCount(count: result.standalone.count, label: "infrastructure", dot: Theme.pathDirectory)
        }
        if !result.agentTools.isEmpty {
            let count = result.agentTools.count
            SummaryCount(count: count, label: count == 1 ? "agent tool" : "agent tools", dot: Theme.roleBoundary)
        }
    }

    @ViewBuilder
    private var details: some View {
        if ungroupedCount > 0 {
            SummaryCount(count: ungroupedCount, label: "other", dot: Theme.tertiaryText)
        }
        let orphanedCount = result.services.count { $0.origin?.isAbandoned == true }
        if orphanedCount > 0 {
            SummaryCount(count: orphanedCount, label: "orphaned", dot: Theme.warning)
        }
    }
}

/// A coloured dot, a bold figure and a label, as in "• 3 infrastructure".
struct SummaryCount: View {
    let value: String
    let label: String
    let dot: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(dot).frame(width: 6, height: 6)
            Text(value)
                .font(.portCaption.weight(.semibold))
                .foregroundStyle(Theme.primaryText)
            Text(label)
                .font(.portCaption)
                .foregroundStyle(Theme.secondaryText)
        }
        // A squeezed count wrapped "dev services" onto two lines.
        .fixedSize()
    }
}

extension SummaryCount {
    init(count: Int, label: String, dot: Color) {
        self.init(value: String(count), label: label, dot: dot)
    }
}

/// A contained element on the window surface: a fact table, the process tree.
struct CardBackground: View {
    var fill: Color = Theme.card
    var border: Color = Theme.separator

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Metrics.cardRadius, style: .continuous)
        shape.fill(fill).overlay(shape.strokeBorder(border, lineWidth: 0.5))
    }
}

/// Every bordered control: one radius, one hairline, a hover fill.
struct ControlBackground: View {
    var fill: Color = Theme.card
    var isHovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Metrics.controlRadius, style: .continuous)
        shape.fill(isHovering ? Theme.cardHover : fill).overlay(shape.strokeBorder(Theme.separator, lineWidth: 0.5))
    }
}

/// Who started a service: an agent, or nobody left alive. As an icon, a live
/// agent is its mark alone and an ended one adds the word, both in the badge's
/// tint, so ending still reads as a warning. Orphaned has no agent to draw and
/// stays a word in either style.
struct OriginBadge: View {
    let origin: ServiceOrigin
    var sessionTitle: String?
    var style: AgentBadgeStyle = .icon

    var body: some View {
        Group {
            if style == .icon, let agent = origin.agent {
                // No chrome behind the mark: a wash under a brand colour halves its
                // contrast. Brand marks keep their colours, single-colour ones are
                // templates and take the text colour.
                HStack(spacing: 4) {
                    Image(agent.iconAssetName)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 12, height: 12)
                        .foregroundStyle(Theme.primaryText)
                    if origin.isAbandoned {
                        TintedBadge(text: "Ended", tint: tint)
                    }
                }
                .fixedSize()
            } else {
                TintedBadge(text: origin.label, tint: tint)
            }
        }
        .help(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(help)
    }

    /// Whether the badge carries words, which is what crowds a row's version out.
    static func isWide(_ origin: ServiceOrigin, style: AgentBadgeStyle) -> Bool {
        style == .name || origin.agent == nil || origin.isAbandoned
    }

    private var tint: Color { origin.isAbandoned ? Theme.warning : Theme.roleBoundary }

    private var help: String {
        let what = switch origin {
        case .orphaned: "Orphaned: its parent exited, so nothing will stop it"
        case .agent(let agent): "Started by \(agent.displayName)"
        case .agentEnded(let agent): "Started by \(agent.displayName), and the session has ended"
        }
        return [what, sessionTitle.map { "Session: \($0)" }].compactMap(\.self).joined(separator: "\n")
    }
}

/// A small uppercase label washed in its own tint: a process role, the
/// stop target, an origin.
struct TintedBadge: View {
    let text: String
    let tint: Color
    /// Off only where a long value beside fixed buttons must give way, such as
    /// the project name in a detail header. Everywhere else a badge is a warning
    /// or a role and must never be cut.
    var fixesSize = true

    var body: some View {
        Text(text)
            .badgeText()
            .lineLimit(1)
            .fixedSize(horizontal: fixesSize, vertical: false)
            .badgeChrome(tint: tint)
    }
}

private extension View {
    func badgeText() -> some View {
        font(.portBadge).textCase(.uppercase).tracking(0.45)
    }

    func badgeChrome(tint: Color) -> some View {
        foregroundStyle(tint)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(
                RoundedRectangle(cornerRadius: Theme.Metrics.badgeRadius, style: .continuous).fill(tint.opacity(0.16))
            )
    }
}

/// The dashboard's text buttons. The primary variant is filled with the accent;
/// every other one is the same outlined control, told apart by icon and tint.
struct ActionButton: View {
    let symbol: String
    let label: String
    var isPrimary = false
    var tint: Color = Theme.primaryText
    let action: () -> Void

    @State private var isHovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
            }
            .fixedSize()
            .foregroundStyle(isPrimary ? Theme.onAccent : tint)
            .padding(.horizontal, 9)
            .frame(height: Theme.Metrics.buttonHeight)
            .background(ControlBackground(fill: isPrimary ? Theme.accent : Theme.card, isHovering: isHovering && !isPrimary))
            .contentShape(Rectangle())
        }
        .buttonStyle(AppControlStyle())
        .opacity(isEnabled ? 1 : 0.4)
        .onHover { isHovering = $0 }
    }
}

/// A connected group with a raised selection, matching macOS segmented controls.
struct SegmentedControl<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, label: String)]
    var font: Font = .mono(11, .medium)
    var isEnabled = true

    private static var inset: CGFloat { 2 }

    var body: some View {
        HStack(spacing: Self.inset) {
            ForEach(options, id: \.value) { option in
                Button {
                    selection = option.value
                } label: {
                    Text(option.label)
                        .font(font)
                        .foregroundStyle(option.value == selection ? Theme.primaryText : Theme.secondaryText)
                        .padding(.horizontal, 9)
                        .frame(height: Theme.Metrics.buttonHeight - 2 * Self.inset)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.Metrics.controlRadius - Self.inset, style: .continuous)
                                .fill(option.value == selection ? Theme.segmentSelected : Color.clear)
                                .shadow(color: .black.opacity(option.value == selection ? 0.12 : 0), radius: 1, y: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(AppControlStyle())
                .accessibilityAddTraits(option.value == selection ? .isSelected : [])
            }
        }
        .padding(Self.inset)
        .background(ControlBackground(fill: Theme.pill))
        .opacity(isEnabled ? 1 : 0.4)
        .disabled(!isEnabled)
    }
}

extension Shape where Self == RoundedRectangle {
    /// The flat row's hover and selection fill, and anything sized to match it.
    static var row: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.Metrics.rowRadius, style: .continuous) }
}

/// Keeps custom-drawn controls responsive to a press, including keyboard activation.
struct AppControlStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}
