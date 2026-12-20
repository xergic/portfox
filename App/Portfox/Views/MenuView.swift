import PortfoxKit
import SwiftUI

struct MenuView: View {
    @Environment(AppState.self) private var state

    /// Snapshot rendering forces the hover state, which has no pointer to trigger it.
    var forcesHover = false
    /// ImageRenderer lays out in a single pass and never renders scroll content,
    /// so snapshots drop the scroll container and render the list in full.
    var scrolls = true

    @State private var listHeight: CGFloat = Theme.Metrics.maximumListHeight
    @State private var query = ""
    @State private var showingActions = false
    @State private var searchFocusRequest = 0
    /// Moved by the arrow keys. Nil until one is pressed, so a fresh query
    /// highlights its first match rather than whatever was picked before.
    @State private var keyboardSelectionID: String?

    var body: some View {
        // A stopped pin cannot match a query, it has no service to search.
        let sections = state.sections(of: state.result.matching(query), showsStoppedPins: query.isEmpty)
        let ordered = sections.drawingOrder
        let selected = selection(in: ordered)
        let target = selected ?? ordered.first
        let selectedID = showingActions ? target?.id : selected?.id
        VStack(spacing: 0) {
            header

            if state.result.services.isEmpty, sections.stoppedPins.isEmpty, state.leftovers.items.isEmpty {
                emptyState
            } else {
                searchField
                if sections.isEmpty && (!query.isEmpty || state.leftovers.items.isEmpty) {
                    noMatches
                } else {
                    ScrollViewReader { proxy in
                        MeasuredScrollView(height: $listHeight, scrolls: scrolls) {
                            ServiceSections(
                                sections: sections, selectedID: selectedID, forcesHover: forcesHover,
                                showsLeftovers: query.isEmpty
                            )
                        }
                        .onChange(of: selectedID) {
                            guard let selectedID else { return }
                            proxy.scrollTo(selectedID)
                        }
                    }
                }
            }

            LeftBehindBanner()
            UpdateBanner()
            Divider().overlay(Theme.separator)
            footer(service: target)
        }
        .frame(width: Theme.Metrics.popoverWidth)
        .background(scrolls ? Color.clear : Theme.sidebarBackground)
        .themedSurface(state.appearance.colorScheme)
        // On the root rather than the field, so the keys still work after a
        // click lands on a row and the field loses focus.
        .onKeyPress { press in handle(press, in: ordered) }
        .onAppear { state.popoverDidAppear() }
        .onDisappear {
            keyboardSelectionID = nil
            query = ""
            state.popoverDidDisappear()
        }
        .onChange(of: query) { keyboardSelectionID = nil }
        .onChange(of: showingActions) { if !showingActions { searchFocusRequest += 1 } }
    }

    private var searchField: some View {
        SearchField(
            text: $query,
            prompt: "Search ports or processes",
            focusesOnAppear: true,
            isLive: scrolls,
            focusRequest: searchFocusRequest
        )
        .padding(.horizontal, Theme.Metrics.contentInset)
        .padding(.top, 2)
        .padding(.bottom, 4)
    }

    private func handle(_ press: KeyPress, in ordered: [RunningService]) -> KeyPress.Result {
        guard !showingActions else { return .ignored }
        switch press.key {
        case .downArrow:
            return moveSelection(by: 1, in: ordered)
        case .upArrow:
            return moveSelection(by: -1, in: ordered)
        case .return:
            guard let service = selection(in: ordered), service.browserURL != nil else { return .ignored }
            state.open(service)
            return .handled
        case .delete where press.phase == .down && press.modifiers.contains(.command):
            guard let service = selection(in: ordered), service.hasHostProcess else { return .ignored }
            Task { await state.stop(service) }
            return .handled
        default:
            return .ignored
        }
    }

    /// The row Return and Cmd-Delete act on. A typed query always has one, so
    /// "5173, Return" opens it without touching the arrows.
    private func selection(in ordered: [RunningService]) -> RunningService? {
        if let keyboardSelectionID, let match = ordered.first(where: { $0.id == keyboardSelectionID }) {
            return match
        }
        return query.isEmpty ? nil : ordered.first
    }

    private func moveSelection(by step: Int, in ordered: [RunningService]) -> KeyPress.Result {
        guard !ordered.isEmpty else { return .ignored }
        let current = selection(in: ordered).flatMap { selected in ordered.firstIndex { $0.id == selected.id } }
        let next = current.map { ($0 + step + ordered.count) % ordered.count } ?? (step > 0 ? 0 : ordered.count - 1)
        keyboardSelectionID = ordered[next].id
        return .handled
    }

    private var header: some View {
        HStack(spacing: 7) {
            AppIconView(size: 22)
            Text(AppInfo.name).font(.system(size: 13, weight: .semibold))
            Text("\(state.serviceCount) listening")
                .font(.portDetail.monospacedDigit())
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
            Spacer(minLength: 4)
            ViewThatFits(in: .horizontal) {
                FreedMemoryLabel()
                Color.clear.frame(width: 0, height: 0)
            }
            agentWaitButton
            IconButton(
                symbol: "arrow.clockwise",
                help: "Refresh",
                symbolSize: Theme.Metrics.headerSymbolSize,
                frameSize: Theme.Metrics.headerButtonSize,
                filled: true,
                spins: state.isRefreshing
            ) {
                Task { await state.refresh(.userRequested) }
            }
        }
        .padding(.horizontal, Theme.Metrics.contentInset)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private var agentWaitButton: some View {
        let isWaiting = state.isWaiting(for: .nextAgentServer)
        return IconButton(
            symbol: isWaiting ? "bell.badge.fill" : "bell.badge",
            tint: isWaiting ? Theme.accentText : Theme.secondaryText,
            help: isWaiting ? "Stop waiting for an agent's server" : "Notify when an agent's next server is up",
            symbolSize: Theme.Metrics.headerSymbolSize,
            frameSize: Theme.Metrics.headerButtonSize,
            filled: true
        ) {
            state.toggleWait(
                for: .nextAgentServer,
                label: String(
                    localized: "an agent's server",
                    comment: "Noun phrase completing 'Stopped waiting for <label>' when waiting for the next agent server times out"
                )
            )
        }
    }

    private var noMatches: some View {
        VStack(spacing: 10) {
            Text("No matching services")
                .font(.portDetail)
                .foregroundStyle(Theme.secondaryText)
            if let port = queriedPort {
                let isWaiting = state.isWaiting(for: .port(port))
                Button(isWaiting ? "Waiting for :\(String(port)), Stop Waiting" : "Notify When :\(String(port)) Is Up") {
                    state.toggleWait(
                        for: .port(port),
                        label: String(
                            localized: "port \(String(port))",
                            comment: "Completes 'Stopped waiting for <label>'; placeholder is the port number"
                        )
                    )
                }
                .controlSize(.small)
            } else {
                Button("Clear Search") { query = "" }
                    .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }

    /// A query that is a bare port number nothing is listening on.
    private var queriedPort: Int? {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard let port = Int(trimmed), (1...65535).contains(port) else { return nil }
        return port
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "moon.zzz")
                .font(.system(size: 22))
                .foregroundStyle(Theme.tertiaryText)
            // "Nothing running" would be a lie when the user hid it all, and it
            // reads as a broken scanner rather than a filter doing its job.
            Text(state.emptyStateMessage)
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondaryText)
            if let error = state.lastError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.danger)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
    }

    private func footer(service: RunningService?) -> some View {
        HStack(spacing: 12) {
            FooterButton(title: "Dashboard", symbol: "sidebar.left", tint: Theme.primaryText) {
                WindowPresenter.showDashboard()
            }
            Spacer()
            ServiceActionsButton(service: service, showingActions: $showingActions)
            IconButton(symbol: "slider.horizontal.3", help: "Preferences", symbolSize: 13, frameSize: 24, filled: true) {
                state.presentedSheet = .preferences
                WindowPresenter.showDashboard()
            }
            // ImageRenderer cannot draw the native menu control.
            if scrolls {
                moreActions
            } else {
                moreLabel
            }
        }
        .padding(.horizontal, Theme.Metrics.contentInset)
        .padding(.vertical, 8)
    }

    private var moreLabel: some View {
        Image(systemName: "ellipsis")
            .foregroundStyle(Theme.secondaryText)
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
    }

    private var moreActions: some View {
        let targets = state.stoppableServices
        return Menu {
            Button("About Portfox  \(AppInfo.versionLabel)") {
                state.presentedSheet = .about
                WindowPresenter.showDashboard()
            }
            if targets.count > 1 {
                Divider()
                // Confirm inside the menu. A modal alert would dismiss the popover.
                Menu("Stop All…") {
                    Button("Stop \(targets.count) Services", role: .destructive) {
                        Task { await state.stopAllVisible(confirmed: Set(targets.map(\.id))) }
                    }
                }
            }
            Divider()
            Button("Quit Portfox") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            moreLabel
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(Theme.secondaryText)
        .accessibilityLabel("More actions")
        .help("More actions")
    }
}

private struct FooterButton: View {
    let title: LocalizedStringKey
    let symbol: String
    var tint: Color = Theme.secondaryText
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                Text(title)
            }
            .foregroundStyle(isHovering ? Theme.primaryText : tint)
            .font(.system(size: 12, weight: .medium))
            .frame(minHeight: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(AppControlStyle())
        .onHover { isHovering = $0 }
    }
}
