import PortfoxKit
import SwiftUI

/// Sticky row above a bottom bar while servers outlived whatever started them.
/// One action for the cleanup the Orphaned, Ended and Duplicate badges point at.
/// Arms on the first press and fires on the second, for the reason on
/// `StopAllButton`: a popover closes before a modal question could arrive.
struct LeftBehindBanner: View {
    @Environment(AppState.self) private var state

    /// The rows the armed question names. Cleared when the set moves.
    @State private var armedIDs: Set<String>?

    var body: some View {
        let ids = Set(state.leftBehindServices.map(\.id))
        let count = ids.count
        if count > 0 {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.warning)
                Text(count == 1 ? "1 server left behind" : "\(count) servers left behind")
                    .foregroundStyle(Theme.primaryText)
                Spacer(minLength: 8)
                Button {
                    guard let armed = armedIDs else {
                        armedIDs = ids
                        return
                    }
                    armedIDs = nil
                    Task { await state.stopLeftBehind(confirmed: armed) }
                } label: {
                    Text(armedIDs.map { "Stop \($0.count)?" } ?? "Stop")
                        .fontWeight(.semibold)
                        .foregroundStyle(armedIDs == nil ? Theme.accentText : Theme.danger)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .font(.portCaption)
            .padding(.horizontal, Theme.Metrics.contentInset)
            .frame(minHeight: 28)
            .background(Theme.warning.opacity(0.12))
            .help("Their agent session ended, their launcher exited, or the same server already runs on another port")
            .onHover { hovering in
                if !hovering { armedIDs = nil }
            }
            .onChange(of: ids) { armedIDs = nil }
        }
    }
}
