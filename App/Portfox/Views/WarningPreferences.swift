import PortfoxKit
import SwiftUI

/// Banners about dev servers that need a look, not about anything starting.
struct WarningPreferences: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var state = state
        @Bindable var limits = state.memoryAlerts
        @Bindable var idle = state.idleAlerts
        PreferencesSection(title: "Resource alerts") {
            PreferenceRow(title: "Warn about memory use", subtitle: memorySubtitle) {
                PreferenceSwitch(isOn: $state.warnsAboutMemory)
            }
            PreferenceDivider()
            limitRow("One server", selection: $limits.perServiceGB, choices: MemoryAlerts.perServiceChoices,
                     isEnabled: state.warnsAboutMemory) { ByteFormat.short(UInt64($0) << 30) }
            PreferenceDivider()
            limitRow("All servers", selection: $limits.totalGB, choices: MemoryAlerts.totalChoices,
                     isEnabled: state.warnsAboutMemory) { ByteFormat.short(UInt64($0) << 30) }
            PreferenceDivider()
            PreferenceRow(title: "Warn about idle agent servers", subtitle: idleSubtitle) {
                PreferenceSwitch(isOn: $state.warnsAboutIdleServers)
            }
            PreferenceDivider()
            limitRow("Idle for", selection: $idle.limitMinutes, choices: IdleAlerts.limitChoices,
                     isEnabled: state.warnsAboutIdleServers, label: IdleWatch.duration)
        }
    }

    private func limitRow(
        _ title: LocalizedStringKey,
        selection: Binding<Int>,
        choices: [Int],
        isEnabled: Bool,
        label: @escaping (Int) -> String
    ) -> some View {
        PreferenceRow(title: title) {
            SegmentedControl(selection: selection, options: choices.map { ($0, label($0)) }, isEnabled: isEnabled)
        }
        .opacity(isEnabled ? 1 : 0.4)
    }

    private var memorySubtitle: LocalizedStringKey {
        blocker(isOn: state.warnsAboutMemory)
            ?? "One banner when a dev server, or all of them together, passes a limit. Databases are left out."
    }

    private var idleSubtitle: LocalizedStringKey {
        if state.warnsAboutIdleServers, state.automaticRefresh, !state.notifier.isAuthorized {
            return "Rows show idle time. Banners need notifications, which macOS has not allowed for Portfox."
        }
        return blocker(isOn: state.warnsAboutIdleServers)
            ?? "One banner with a Stop button when a server a coding agent started has been idle for the time below"
    }

    /// Says why a checked box stays quiet, rather than letting it look broken.
    private func blocker(isOn: Bool) -> LocalizedStringKey? {
        guard isOn else { return nil }
        if !state.notifier.isAuthorized { return "Needs notifications, which macOS has not allowed for Portfox." }
        if !state.automaticRefresh {
            return "Automatic refresh is off. Nothing is measured in the background."
        }
        return nil
    }
}
