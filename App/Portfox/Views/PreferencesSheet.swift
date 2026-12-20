import KeyboardShortcuts
import PortfoxKit
import SwiftUI

struct PreferencesSheet: View {
    /// How a service gets onto the ignore list, shown wherever the list is empty.
    private static let ignoreHint: LocalizedStringKey = "Right-click any service and choose Ignore Service to hide it everywhere"

    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var launchAtLogin = LaunchAtLogin()
    @State private var page: Page
    @State private var category: PreferencesCategory
    @State private var contentHeight: CGFloat = 460

    @State private var ignoredHeight: CGFloat = Theme.Metrics.maximumListHeight

    /// Snapshots expand all sections so controls below the fold are visible.
    var scrolls = true

    init(page: Page = .preferences, category: PreferencesCategory = .general, scrolls: Bool = true) {
        _page = State(initialValue: page)
        _category = State(initialValue: page == .ignored ? .filtering : category)
        self.scrolls = scrolls
    }

    var body: some View {
        VStack(spacing: 0) {
            PreferencesToolbar(selection: Binding(
                get: { category },
                set: { category = $0; page = .preferences }
            ))
            Divider()
            if page == .ignored {
                HStack {
                    Button { page = .preferences } label: {
                        Label("Filtering", systemImage: "chevron.left")
                    }
                    .buttonStyle(.borderless)
                    Spacer()
                    Text("Ignored services").font(.headline)
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                ignoredContent
            } else {
                settings
            }
            Divider()
            footer
        }
        .frame(width: 690)
        .background(Theme.toolbarBackground)
        .themedSurface(state.appearance.colorScheme)
        .background {
            Button("Close Settings") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    private var settings: some View {
        MeasuredScrollView(height: $contentHeight, maximum: 460, scrolls: scrolls) {
            sections
        }
        .background(Theme.card)
        .id(category)
    }

    private var sections: some View {
        VStack(alignment: .leading, spacing: 18) {
            switch category {
            case .general: generalSection
            case .appearance: appearanceSection
            case .discovery: discoverySection
            case .filtering: filteringSection
            case .warnings: WarningPreferences()
            case .applications: applicationsSection
            case .agents: AgentPreferences()
            }
        }
        .padding(20)
    }

    private var discoverySection: some View {
        PreferencesSection(title: "Discovery and refresh") {
            @Bindable var state = state
            PreferenceRow(
                title: "Refresh automatically",
                subtitle: "Scan for listening services while a window is open"
            ) {
                PreferenceSwitch(isOn: $state.automaticRefresh)
            }
            PreferenceDivider()
            PreferenceRow(title: "Polling interval") {
                SegmentedControl(
                    selection: $state.pollingSeconds,
                    options: AppState.pollingChoices.map { ($0, "\(String($0))s") },
                    isEnabled: state.automaticRefresh
                )
            }
            .opacity(state.automaticRefresh ? 1 : 0.4)
            PreferenceDivider()
            PreferenceRow(
                title: "Check HTTP status",
                subtitle: "Check once when a service starts or Portfox opens"
            ) {
                PreferenceSwitch(isOn: $state.checksHealth)
            }
            PreferenceDivider()
            arrivalNotificationRow
        }
    }

    /// Enabled whichever way the loop is set, matching the CPU toggle. Turning it
    /// on now so it works when the loop comes back is a reasonable thing to want,
    /// and only the polling control is genuinely inert without the loop.
    private var arrivalNotificationRow: some View {
        @Bindable var notifier = state.notifier
        return VStack(spacing: 0) {
            PreferenceRow(title: "Notify when a service appears", subtitle: arrivalSubtitle) {
                PreferenceSwitch(isOn: $notifier.isEnabled)
            }
            if let error = state.notifier.lastError {
                Text(error)
                    .font(.portCaption)
                    .foregroundStyle(Theme.danger)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.Metrics.rowPaddingH)
                    .padding(.bottom, 10)
            }
        }
    }

    /// Nothing is scanned in the background with the loop off, so an arrival is
    /// only noticed the next time a window opens.
    private var arrivalSubtitle: LocalizedStringKey {
        state.automaticRefresh
            ? "A banner when something starts listening. Ignored and system ports are left out."
            : "Automatic refresh is off. Nothing is scanned in the background."
    }
}

extension PreferencesSheet {
    @ViewBuilder
    private var appearanceSection: some View {
        @Bindable var appearance = state.appearance
        PreferencesSection(title: "Appearance") {
            PreferenceRow(
                title: "Theme",
                subtitle: "System follows your Mac’s appearance"
            ) {
                SegmentedControl(
                    selection: $appearance.preference,
                    options: AppAppearance.allCases.map { ($0, $0.displayName) }
                )
            }
        }
        PreferencesSection(title: "Service list") {
            @Bindable var state = state
            PreferenceRow(
                title: "Show count in menu bar",
                subtitle: "Display the number of active services beside the icon"
            ) {
                PreferenceSwitch(isOn: $state.showsMenuBarCount)
            }
            PreferenceDivider()
            PreferenceRow(
                title: "Service list layout",
                subtitle: "Choose which name appears first in each row"
            ) {
                SegmentedControl(
                    selection: $state.cellLayout,
                    options: ServiceCellLayout.allCases.map { ($0, $0.displayName) }
                )
            }
            PreferenceDivider()
            PreferenceRow(
                title: "Agent badges",
                subtitle: "Identify the agent that started each service"
            ) {
                SegmentedControl(
                    selection: $state.agentBadgeStyle,
                    options: AgentBadgeStyle.allCases.map { ($0, $0.displayName) }
                )
            }
            PreferenceDivider()
            PreferenceRow(
                title: "Compact rows",
                subtitle: "Fit more services in the menu bar popover"
            ) {
                PreferenceSwitch(isOn: $state.compactRows)
            }
            PreferenceDivider()
            PreferenceRow(
                title: "Show versions",
                subtitle: "Show project and service versions in the menu and dashboard"
            ) {
                PreferenceSwitch(isOn: $state.showsVersions)
            }
            PreferenceDivider()
            PreferenceRow(
                title: "Show uptime",
                subtitle: "Show how long each service has been running"
            ) {
                PreferenceSwitch(isOn: $state.showsUptime)
            }
            PreferenceDivider()
            PreferenceRow(
                title: "Show CPU usage",
                subtitle: cpuSubtitle
            ) {
                PreferenceSwitch(isOn: $state.showsCPU)
            }
        }
    }

    /// CPU is a rate measured between two ticks. With the loop off there is never
    /// a second tick, so the row would sit empty and the toggle would look broken.
    private var cpuSubtitle: LocalizedStringKey {
        state.automaticRefresh
            ? "Percent of one core, listener and workers together, as Activity Monitor counts it"
            : "Automatic refresh is off. It is measured between two scans."
    }

    private var applicationsSection: some View {
        PreferencesSection(title: "Open with") {
            @Bindable var state = state
            PreferenceRow(
                title: "Editor",
                subtitle: "Open in… opens the service's repository"
            ) {
                AppMenu(
                    apps: ExternalApps.editors,
                    selection: $state.editorBundleID,
                    fallback: "None found"
                )
            }
            PreferenceDivider()
            PreferenceRow(title: "Terminal", subtitle: terminalSubtitle) {
                AppMenu(
                    apps: ExternalApps.terminals,
                    selection: $state.terminalBundleID,
                    fallback: "None found"
                )
            }
        }
    }

    private var terminalSubtitle: LocalizedStringKey {
        guard let terminal = state.terminalApp else {
            return "Opens a window in the directory the service runs in"
        }
        if state.canRestart {
            return "Opens a window in the directory the service runs in, and runs Restart"
        }
        // swiftlint:disable:next line_length
        return "Opens a window in the directory the service runs in. \(terminal.name) cannot be asked to run a command, so Restart becomes Stop and Copy Command."
    }

    private var filteringSection: some View {
        PreferencesSection(title: "Visible services") {
            @Bindable var state = state
            PreferenceRow(
                title: "Show all listeners",
                subtitle: "Include background system ports such as CUPS or mDNSResponder"
            ) {
                PreferenceSwitch(isOn: $state.showAllListeners)
            }
            PreferenceDivider()
            PreferenceRow(
                title: "Show agent leftovers",
                subtitle: "List processes a coding agent left running that hold no port, such as a test watcher"
            ) {
                PreferenceSwitch(isOn: Binding(get: { state.leftovers.isEnabled }, set: { state.setShowsLeftovers($0) }))
            }
            PreferenceDivider()
            PreferenceRow(
                title: "Hide infrastructure and daemons",
                subtitle: "Leave out databases, daemons and anything without a project, and drop them from the counts"
            ) {
                PreferenceSwitch(isOn: $state.hidesDaemons)
            }
            PreferenceDivider()
            PreferenceRow(
                title: "Group related services by project",
                subtitle: "Fold sibling repositories under their shared parent directory"
            ) {
                PreferenceSwitch(isOn: $state.groupSiblingRepositories)
            }
            PreferenceDivider()
            DisclosureRow(
                title: "Ignored services",
                subtitle: ignoredSubtitle,
                value: state.ignoredEntries.isEmpty ? nil : String(state.ignoredEntries.count)
            ) {
                page = .ignored
            }
        }
    }

    // MARK: - Ignored services screen

    private var ignoredContent: some View {
        MeasuredScrollView(height: $ignoredHeight, scrolls: scrolls) { ignoredList }
    }

    @ViewBuilder
    private var ignoredList: some View {
        if state.ignoredEntries.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "eye")
                    .font(.system(size: 22))
                    .foregroundStyle(Theme.tertiaryText)
                Text("Nothing is ignored")
                    .font(.portSectionLabel)
                    .foregroundStyle(Theme.secondaryText)
                Text(Self.ignoreHint)
                    .font(.portCaption)
                    .foregroundStyle(Theme.tertiaryText)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
        } else {
            PreferencesCard {
                ForEach(Array(sortedIgnored.enumerated()), id: \.element.id) { index, entry in
                    if index > 0 {
                        PreferenceDivider()
                    }
                    IgnoredServiceRow(entry: entry) { state.stopIgnoring(entry.key) }
                }
            }
            .padding(14)
        }
    }

    private var ignoredSubtitle: LocalizedStringKey {
        state.ignoredEntries.isEmpty ? Self.ignoreHint : "Hidden from every list, matched by port and project or binary"
    }

    /// By port, because insertion order tells the user nothing.
    private var sortedIgnored: [IgnoredService] {
        state.ignoredEntries.sorted { ($0.port, $0.name) < ($1.port, $1.name) }
    }

    private var generalSection: some View {
        PreferencesSection(title: "Startup and behavior") {
            PreferenceRow(
                title: "Launch at login",
                subtitle: "Open Portfox in the menu bar when you sign in"
            ) {
                PreferenceSwitch(isOn: Binding(
                    get: { launchAtLogin.isEnabled },
                    set: { launchAtLogin.set($0) }
                ))
            }
            if let error = launchAtLogin.lastError {
                Text(error)
                    .font(.portCaption)
                    .foregroundStyle(Theme.danger)
                    .padding(.horizontal, Theme.Metrics.rowPaddingH)
                    .padding(.bottom, 10)
            }
            if Updater.shared.isAvailable {
                PreferenceDivider()
                updateRows
            }
            PreferenceDivider()
            PreferenceRow(
                title: "Menu bar shortcut",
                subtitle: "Show or hide the menu from any app"
            ) {
                KeyboardShortcuts.Recorder(for: .togglePopover).frame(width: 140)
            }
            PreferenceDivider()
            @Bindable var state = state
            PreferenceRow(
                title: "Share anonymous usage data",
                subtitle: "Never includes project names, paths or ports"
            ) {
                PreferenceSwitch(isOn: $state.sharesUsageData)
            }
        }
    }

    @ViewBuilder private var updateRows: some View {
        @Bindable var updater = Updater.shared
        PreferenceRow(
            title: "Check for updates automatically",
            subtitle: "Look for a new version once a day"
        ) {
            PreferenceSwitch(isOn: $updater.automaticallyChecks)
        }
        PreferenceDivider()
        PreferenceRow(title: "Check for updates") {
            Button("Check Now") { state.checkForUpdates() }
                .disabled(!updater.canCheckForUpdates)
        }
    }

    private var footer: some View {
        HStack {
            if category == .agents {
                Link(destination: AppInfo.repositoryURL.appendingPathComponent("blob/main/docs/agent-integrations.md")) {
                    Label("Setup guide", systemImage: "arrow.up.right.square")
                }
            } else {
                Text(AppInfo.name + " " + AppInfo.versionLabel)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            Button("Done") { dismiss() }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}

/// A settings row that opens a screen of its own, showing what is behind it.
private struct DisclosureRow: View {
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    let value: String?
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            PreferenceRow(title: title, subtitle: subtitle) {
                HStack(spacing: 6) {
                    Group {
                        if let value {
                            Text(value)
                        } else {
                            Text("None", comment: "Shown on the Ignored services row when no services are ignored")
                        }
                    }
                    .font(value == nil ? .portCaption : .portVersion)
                    .foregroundStyle(Theme.tertiaryText)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(isHovering ? Theme.primaryText : Theme.tertiaryText)
                }
            }
            .background(isHovering ? Theme.cardHover : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

/// The stored name and detail, not a live lookup. This row has to read correctly
/// while nothing is running on that port.
private struct IgnoredServiceRow: View {
    let entry: IgnoredService
    let onRemove: () -> Void

    var body: some View {
        PreferenceRow(verbatimTitle: entry.name, verbatimSubtitle: entry.detail) {
            PortPill(port: entry.port)
        } control: {
            IconButton(symbol: "xmark", help: "Stop ignoring \(entry.name)", action: onRemove)
        }
    }
}
