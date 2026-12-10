import PortfoxKit
import SwiftUI

/// "Left running by agents": processes that hold no port, under the services.
/// Only with "Show agent leftovers" on, and only on an unfiltered list, since a
/// search or a category chip cannot match a process that is not a service.
struct LeftoverSection: View {
    @Environment(AppState.self) private var state
    var forcesHover = false

    var body: some View {
        let items = state.leftovers.items
        if state.leftovers.isEnabled, !items.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                SectionHeader(title: "Left running by agents", trailing: items.count == 1 ? "1 process" : "\(items.count) processes")
                RowList(items) { LeftoverRow(leftover: $0, forcedHover: forcesHover) }
            }
        }
    }
}

private struct LeftoverRow: View {
    @Environment(AppState.self) private var state
    let leftover: LeftoverProcess
    var forcedHover = false

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 10) {
            ServiceIconView(type: leftover.type, size: Theme.Metrics.rowIcon(compact: state.compactRows))
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(leftover.displayName)
                        .font(.portName)
                        .foregroundStyle(Theme.primaryText)
                        .lineLimit(1)
                    OriginBadge(origin: leftover.origin, style: state.agentBadgeStyle)
                }
                if let folder = leftover.project?.name ?? leftover.root.workingDirectoryURL?.lastPathComponent {
                    Text(folder)
                        .font(.portDetail)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            if isHovering || forcedHover {
                IconButton(symbol: "stop.fill", tint: Theme.danger, help: "Stop") {
                    Task { await state.stop(leftover) }
                }
            } else {
                LeftoverMemoryLabel(id: leftover.id)
            }
        }
        .padding(.horizontal, Theme.Metrics.listRowPaddingH)
        .padding(.vertical, Theme.Metrics.rowPaddingV(compact: state.compactRows))
        .background(RoundedRectangle.row.fill(isHovering ? Theme.cardHover : .clear))
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovering = hovering }
        }
        .help(leftover.root.command)
        .opacity(state.leftovers.busyIDs.contains(leftover.id) ? 0.5 : 1)
    }
}

/// A leaf, so a memory sample redraws this label and not the row.
private struct LeftoverMemoryLabel: View {
    @Environment(AppState.self) private var state
    let id: String

    var body: some View {
        if let bytes = state.leftovers.memoryByID[id] {
            Text(ByteFormat.short(bytes))
                .font(.portSubtitle)
                .foregroundStyle(Theme.tertiaryText)
        }
    }
}
