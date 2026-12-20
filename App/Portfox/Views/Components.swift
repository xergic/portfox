import PortfoxKit
import SwiftUI

/// A coloured dot, a bold figure and a label, as in "• 3 infrastructure".
struct SummaryCount: View {
    let value: String
    let label: LocalizedStringKey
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
                        TintedBadge(
                            text: String(
                                localized: "Ended",
                                comment: "Badge beside a coding agent icon showing its session has ended"
                            ),
                            tint: tint
                        )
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
        case .orphaned:
            String(
                localized: "Orphaned: its parent exited, so nothing will stop it",
                comment: "Tooltip on the Orphaned badge"
            )
        case .agent(let agent):
            String(
                localized: "Started by \(agent.displayName)",
                comment: "Tooltip or notification text naming the coding agent that started a service"
            )
        case .agentEnded(let agent):
            String(
                localized: "Started by \(agent.displayName), and the session has ended",
                comment: "Tooltip on an ended agent badge; placeholder is the agent name"
            )
        }
        return [what, sessionTitle.map {
            String(
                localized: "Session: \($0)",
                comment: "Second line of agent badge tooltip showing the agent session title; placeholder is the session title"
            )
        }].compactMap(\.self).joined(separator: "\n")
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
    let label: LocalizedStringKey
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
            .foregroundStyle(isPrimary ? .white : tint)
            .padding(.horizontal, 9)
            .frame(height: Theme.Metrics.buttonHeight)
            .background(ControlBackground(fill: isPrimary ? Color.accentColor : Theme.card, isHovering: isHovering && !isPrimary))
            .contentShape(Rectangle())
        }
        .buttonStyle(AppControlStyle())
        .opacity(isEnabled ? 1 : 0.4)
        .onHover { isHovering = $0 }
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
