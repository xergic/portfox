import PortfoxKit
import SwiftUI

struct ServiceActionsButton: View {
    let service: RunningService?
    @Binding var showingActions: Bool

    var body: some View {
        Button {
            showingActions.toggle()
        } label: {
            HStack(spacing: 5) {
                Text("Actions")
                Text("⌘K")
                    .font(.portCaption)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Theme.cardHover, in: RoundedRectangle(cornerRadius: 4))
            }
            .font(.portDetail)
            .foregroundStyle(Theme.primaryText)
            .frame(minHeight: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(service == nil)
        .help("Quick actions for the selected service")
        .keyboardShortcut("k", modifiers: .command)
        .popover(isPresented: $showingActions, arrowEdge: .bottom) {
            if let service {
                ServiceActions(service: service)
            }
        }
        // Never retarget an open destructive action as the scan changes.
        .onChange(of: service?.id) { showingActions = false }
    }
}

private struct ServiceActions: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    let service: RunningService
    @State private var query = ""
    @State private var index = 0

    private enum Action: String {
        case open = "Open in Browser"
        case copyURL = "Copy URL"
        case copyPort = "Copy Port"
        case reveal = "Reveal in Finder"
        case restart = "Restart Service"
        case stop = "Stop Service"

        var symbol: String {
            switch self {
            case .open: "arrow.up.forward.app"
            case .copyURL, .copyPort: "doc.on.doc"
            case .reveal: "folder"
            case .restart: "arrow.clockwise"
            case .stop: "stop.fill"
            }
        }
    }

    private var actions: [Action] {
        var items: [Action] = service.browserURL == nil ? [.copyPort] : [.open, .copyURL]
        if service.revealDirectory != nil { items.append(.reveal) }
        if state.canRestart, state.relaunchableServiceIDs.contains(service.id) { items.append(.restart) }
        if service.hasHostProcess { items.append(.stop) }
        return items.filter { query.isEmpty || $0.rawValue.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        let matches = actions
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                ServiceIconView(type: service.type)
                Text(service.displayName).font(.portName)
                Text(String(service.port)).foregroundStyle(Theme.secondaryText)
            }
            .padding(6)
            SearchField(text: $query, prompt: "Find an action", focusesOnAppear: true)
            ForEach(Array(matches.enumerated()), id: \.element) { offset, item in
                Button { perform(item) } label: {
                    Label(item.rawValue, systemImage: item.symbol)
                        .foregroundStyle(offset == index ? .white : item == .stop ? Theme.danger : Theme.primaryText)
                        .padding(7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(offset == index ? Color.accentColor : .clear, in: RoundedRectangle.row)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { if $0 { index = offset } }
                .accessibilityAddTraits(offset == index ? .isSelected : [])
            }
            if matches.isEmpty { Text("No matching actions").padding(8) }
        }
        .padding(10)
        .frame(width: 290)
        .onChange(of: matches) { index = 0 }
        .onKeyPress(.downArrow) { index = min(index + 1, max(matches.count - 1, 0)); return .handled }
        .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
        .onKeyPress(.return, phases: .down) { _ in
            if matches.indices.contains(index) { perform(matches[index]) }
            return .handled
        }
    }

    private func perform(_ action: Action) {
        dismiss()
        switch action {
        case .open: state.open(service)
        case .copyURL, .copyPort: state.copyURL(service)
        case .reveal: state.reveal(service)
        case .restart: Task { await state.restart(service) }
        case .stop: Task { await state.stop(service) }
        }
    }
}
