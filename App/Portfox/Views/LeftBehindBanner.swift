import PortfoxKit
import SwiftUI

/// Sticky row above a bottom bar while servers outlived whatever started them.
/// One action for the cleanup the Orphaned, Ended and Duplicate badges point at.
/// Arms on the first press and fires on the second, for the reason on
/// `StopAllButton`: a popover closes before a modal question could arrive.
struct LeftBehindBanner: View {
    @Environment(AppState.self) private var state

    @State private var isArmed = false

    var body: some View {
        let count = state.leftBehindServices.count
        if count > 0 {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.warning)
                Text(count == 1 ? "1 server left behind" : "\(count) servers left behind")
                    .foregroundStyle(Theme.primaryText)
                Spacer(minLength: 8)
                Button {
                    guard isArmed else {
                        isArmed = true
                        return
                    }
                    isArmed = false
                    Task { await state.stopLeftBehind() }
                } label: {
                    Text(isArmed ? "Stop \(count)?" : "Stop")
                        .fontWeight(.semibold)
                        .foregroundStyle(isArmed ? Theme.danger : Theme.accentText)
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
                if !hovering { isArmed = false }
            }
        }
    }
}
