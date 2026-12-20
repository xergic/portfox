import PortfoxKit
import SwiftUI

struct DashboardContent: View {
    @Environment(AppState.self) private var state
    @Bindable var dashboard: DashboardState
    var scrolls = true
    var forcesHover = false
    @AppStorage("dashboard.showsInspector") private var showsInspector = true
    @State private var searchFocusRequest = 0
    @FocusState private var tableFocused: Bool
    @State private var showingActions = false
    @State private var paneHeight = Theme.Metrics.dashboardHeight

    var body: some View {
        let rows = dashboard.rows(in: state)
        let selected = dashboard.selection(among: rows)
        HStack(spacing: 0) {
            ServiceListPane(dashboard: dashboard, scrolls: scrolls)
                .frame(width: Theme.Metrics.sidebarWidth)
            Divider()
            VStack(spacing: 0) {
                toolbar(rows.count, selected: selected)
                Divider()
                if let error = state.lastError { ErrorBanner(message: error) }
                let table = ServiceTable(
                    dashboard: dashboard, rows: rows, selectedID: selected?.id,
                    scrolls: scrolls, forcesHover: forcesHover,
                    maximumHeight: showsInspector && selected != nil ? max(130, paneHeight * 0.42) : nil,
                    focusTable: { tableFocused = true }
                )
                if scrolls {
                    table
                        .focusable()
                        .focusEffectDisabled()
                        .focused($tableFocused)
                        .defaultFocus($tableFocused, true)
                        .onKeyPress(phases: .down) { press in
                            guard !showingActions, press.key == .delete, press.modifiers.contains(.command),
                                  let selected, selected.id == dashboard.selectedServiceID,
                                  selected.hasHostProcess, !state.isBusy(selected) else { return .ignored }
                            Task { await state.stop(selected) }
                            return .handled
                        }
                } else {
                    table
                }
                if let selected, showsInspector {
                    Divider()
                    ServiceDetailPane(service: selected, dashboard: dashboard, scrolls: scrolls)
                        .id(selected.id)
                }
                if dashboard.scope == .leftBehind { LeftBehindBanner() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { paneHeight = $0 }
        .background {
            if scrolls {
                Button("Search") { searchFocusRequest += 1 }
                    .keyboardShortcut("f", modifiers: .command)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
        }
        .onKeyPress(.downArrow) { move(1, through: rows) }
        .onKeyPress(.upArrow) { move(-1, through: rows) }
        .onKeyPress(.return) {
            guard !showingActions, let selected, selected.browserURL != nil else { return .ignored }
            state.open(selected)
            return .handled
        }
        .onChange(of: state.result.groups.map(\.id)) {
            if case .project(let id) = dashboard.scope, !state.result.groups.contains(where: { $0.id == id }) {
                dashboard.scope = .all
            }
        }
        .onChange(of: state.hasRunningIgnoredServices) {
            if !state.hasRunningIgnoredServices && dashboard.scope == .ignored { dashboard.scope = .all }
        }
        .onChange(of: state.hidesDaemons) {
            if state.hidesDaemons && dashboard.scope == .infrastructure { dashboard.scope = .all }
        }
        .onChange(of: state.showAllListeners) {
            if !state.showAllListeners && dashboard.scope == .system { dashboard.scope = .all }
        }
    }

    private func move(_ step: Int, through rows: [RunningService]) -> KeyPress.Result {
        guard !showingActions, !rows.isEmpty else { return .ignored }
        let index = rows.firstIndex { $0.id == dashboard.selectedServiceID } ?? 0
        dashboard.selectedServiceID = rows[(index + step + rows.count) % rows.count].id
        return .handled
    }

    private func toolbar(_ count: Int, selected: RunningService?) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(dashboard.scope.title(in: state.result)).font(.system(size: 15, weight: .semibold))
                Text(count == 1 ? "1 service" : "\(count) services")
                    .font(.portCaption).foregroundStyle(Theme.secondaryText)
            }
            .lineLimit(1)
            .frame(minWidth: 105, alignment: .leading)
            Spacer(minLength: 0)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { WatchedMemoryLabel(); FreedMemoryLabel() }
                FreedMemoryLabel()
            }
            IconButton(symbol: "arrow.clockwise", help: "Refresh", symbolSize: 13, frameSize: 28, filled: true, spins: state.isRefreshing) {
                Task { await state.refresh(.userRequested) }
            }
            IconButton(
                symbol: "rectangle.bottomthird.inset.filled",
                tint: showsInspector ? Theme.accent : Theme.secondaryText,
                help: showsInspector ? "Hide inspector (⌥⌘I)" : "Show inspector (⌥⌘I)",
                symbolSize: 15,
                frameSize: 28,
                filled: true
            ) { showsInspector.toggle() }
            .keyboardShortcut("i", modifiers: [.command, .option])
            ServiceActionsButton(service: selected, showingActions: $showingActions)
            SearchField(
                text: $dashboard.search, prompt: "Search services", isLive: scrolls,
                focusRequest: searchFocusRequest, showsShortcut: true
            )
                .frame(width: 202)
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .background(Theme.card)
    }
}
