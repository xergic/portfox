import PortfoxKit
import SwiftUI

enum ServiceColumn: String, CaseIterable {
    case name
    case project
    case port
    case pid
    case source

    var title: String {
        switch self {
        case .name: String(localized: "Service", comment: "Service table column header for the service name")
        case .project: String(localized: "Project", comment: "Service table column header for the project name")
        case .port: String(localized: "Port", comment: "Service table column header for the TCP port number")
        case .pid: String(localized: "PID", comment: "Service table column header for the process ID")
        case .source: String(localized: "Started by", comment: "Service table column header for what started the service")
        }
    }

    func before(_ lhs: RunningService, _ rhs: RunningService) -> Bool {
        switch self {
        case .port: lhs.port < rhs.port
        case .pid: lhs.listenerProcess.pid < rhs.listenerProcess.pid
        case .name: lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
        case .project: Self.projectName(lhs).localizedStandardCompare(Self.projectName(rhs)) == .orderedAscending
        case .source: Self.sourceName(lhs).localizedStandardCompare(Self.sourceName(rhs)) == .orderedAscending
        }
    }

    static func projectName(_ service: RunningService) -> String {
        if service.projectIdentifiesService, let project = service.project { return project.name }
        return service.container?.displayLabel ?? "–"
    }

    static func sourceName(_ service: RunningService) -> String {
        service.origin?.agent?.displayName ?? service.origin?.label ?? service.installationSource ?? "–"
    }

    var width: CGFloat? {
        switch self {
        case .name, .project: nil
        case .port: 78
        case .pid: 78
        case .source: 154
        }
    }
}

struct ServiceTable: View {
    @Environment(AppState.self) private var state
    @Bindable var dashboard: DashboardState
    let rows: [RunningService]
    let selectedID: String?
    let scrolls: Bool
    let forcesHover: Bool
    let maximumHeight: CGFloat?
    let focusTable: () -> Void
    @State private var height: CGFloat = 240
    @State private var hoveredID: String?

    var body: some View {
        VStack(spacing: 0) {
            headings
            ScrollViewReader { proxy in
                MeasuredScrollView(height: $height, maximum: maximumHeight, scrolls: scrolls) { contents }
                    .onChange(of: selectedID, initial: true) { scrollToSelection(proxy) }
                    .onChange(of: dashboard.sortColumn) { scrollToSelection(proxy) }
                    .onChange(of: dashboard.ascending) { scrollToSelection(proxy) }
                    .onChange(of: maximumHeight != nil) { scrollToSelection(proxy) }
            }
        }
        .padding(.horizontal, 10)
    }

    private func scrollToSelection(_ proxy: ScrollViewProxy) {
        if let selectedID { proxy.scrollTo(selectedID) }
    }

    private var headings: some View {
        HStack(spacing: 12) {
            ForEach(ServiceColumn.allCases, id: \.self) { column in
                Button {
                    if dashboard.sortColumn == column {
                        if dashboard.ascending {
                            dashboard.ascending = false
                        } else {
                            dashboard.sortColumn = nil
                        }
                    } else {
                        dashboard.sortColumn = column
                        dashboard.ascending = true
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(column.title)
                        Spacer(minLength: 0)
                        if dashboard.sortColumn == column {
                            Image(systemName: dashboard.ascending ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        if column != .source { Divider().frame(height: 15) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(width: column.width)
                .accessibilityLabel("Sort by \(column.title)")
                .accessibilityValue(
                    dashboard.sortColumn == column
                        ? Text(dashboard.ascending ? "Ascending" : "Descending")
                        : Text(verbatim: "")
                )
            }
        }
        .font(.portDetail.weight(.medium))
        .foregroundStyle(Theme.secondaryText)
        .padding(.horizontal, 10)
        .frame(height: 31)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var contents: some View {
        VStack(spacing: 0) {
            if rows.isEmpty {
                emptyState
            }
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, service in
                row(service, striped: !index.isMultiple(of: 2))
                    .id(service.id)
            }
            if dashboard.scope == .all && dashboard.search.isEmpty {
                ForEach(state.stoppedPins) { pin in
                    PinPlaceholderRow(pin: pin, forcedHover: forcesHover)
                }
                LeftoverSection(forcesHover: forcesHover)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var emptyState: some View {
        let searching = !dashboard.search.isEmpty
        let all = dashboard.scope == .all
        if searching || !all || (state.stoppedPins.isEmpty && state.leftovers.items.isEmpty) {
            VStack(spacing: 9) {
                Image(systemName: searching ? "magnifyingglass" : "server.rack")
                    .font(.title)
                    .foregroundStyle(Theme.secondaryText)
                Text(
                    searching
                        ? String(localized: "No matching services", comment: "Empty state when search matches no services")
                        : all
                            ? state.emptyStateMessage
                            : String(
                                localized: "No services in this view",
                                comment: "Empty state when a filtered dashboard scope has no services"
                            )
                )
                    .font(.headline)
                if searching {
                    Button("Clear Search") { dashboard.search = "" }
                } else if !all {
                    Button("Show All Services") { dashboard.scope = .all }
                }
            }
            .padding(.vertical, 40)
            .frame(maxWidth: .infinity)
        }
    }

    private func row(_ service: RunningService, striped: Bool) -> some View {
        let selected = selectedID == service.id
        let fill = hoveredID == service.id ? Theme.cardHover : striped ? Theme.card : .clear
        return Button {
            dashboard.selectedServiceID = service.id
            focusTable()
        } label: {
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    ServiceIconView(type: service.type, size: 17)
                    Text(service.displayName).fontWeight(.medium)
                    if service.projectIdentifiesService, let subpath = service.project?.subpath, !subpath.isEmpty {
                        Text(subpath)
                            .font(.portDetail)
                            .foregroundStyle(selected ? Theme.onAccent : Theme.secondaryText)
                            .truncationMode(.middle)
                            .help(subpath)
                    }
                    if state.isPinned(service) { Image(systemName: "pin.fill").font(.portCaption) }
                    if state.isWatched(service) { Image(systemName: "bell.fill").font(.portCaption) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(ServiceColumn.projectName(service))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(String(service.port)).fontWeight(.medium).monospacedDigit()
                    .frame(width: ServiceColumn.port.width, alignment: .leading)
                Text(service.hasHostProcess ? String(service.listenerProcess.pid) : "–").monospacedDigit()
                    .frame(width: ServiceColumn.pid.width, alignment: .leading)
                HStack(spacing: 5) {
                    if let agent = service.origin?.agent {
                        Image(agent.iconAssetName).resizable().scaledToFit().frame(width: 14, height: 14)
                    }
                    Text(ServiceColumn.sourceName(service))
                    if service.origin?.isAbandoned == true {
                        Image(systemName: "exclamationmark.triangle")
                            .foregroundStyle(selected ? Theme.onAccent : Theme.warning)
                            .help(service.origin?.label ?? "")
                    }
                }
                .frame(width: ServiceColumn.source.width, alignment: .leading)
            }
            .font(.system(size: 13))
            .lineLimit(1)
            .foregroundStyle(selected ? Theme.onAccent : Theme.primaryText)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(selected ? Theme.selection : fill, in: RoundedRectangle.row)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { inside in
            if inside { hoveredID = service.id } else if hoveredID == service.id { hoveredID = nil }
        }
        .contextMenu { ServiceContextMenu(service: service) }
    }
}
