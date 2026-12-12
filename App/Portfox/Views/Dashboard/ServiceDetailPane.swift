import PortfoxKit
import SwiftUI

struct ServiceDetailPane: View {
    @Environment(AppState.self) private var state
    let service: RunningService
    @Bindable var dashboard: DashboardState
    var scrolls = true

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The padding lives inside the scroll view, not around it, so the overlay
    /// scroller rides the window edge instead of sitting on top of the content.
    @ViewBuilder
    private var content: some View {
        if scrolls {
            ScrollView { panels.padding(16) }.scrollBounceBehavior(.basedOnSize)
        } else {
            panels.padding(16)
        }
    }

    private var uptime: String? {
        guard state.showsUptime, let start = service.listenerProcess.startTime else { return nil }
        return Uptime.duration(since: start)
    }

    private var showsMetrics: Bool {
        service.hasHostProcess && (state.showsCPU || uptime != nil)
    }

    private var panels: some View {
        VStack(alignment: .leading, spacing: 16) {
            ServiceHeaderView(service: service, projectIconPath: service.project?.iconPath)
            if showsMetrics {
                ServiceMetrics(pid: service.listenerProcess.pid, uptime: uptime)
            }

            HStack(alignment: .top, spacing: 16) {
                metadata
                if service.localURL != nil {
                    inspection
                }
            }

            // A container's real process lives in a VM. The tree here would be
            // the forwarder's, identical on every row of the stack.
            if service.hasHostProcess {
                ProcessTreeCard(service: service)
            }
        }
    }

    private var metadata: some View {
        DetailCard(title: "Process") {
            VStack(spacing: 8) {
                if state.showsVersions {
                    if service.projectIdentifiesService, let version = service.project?.version {
                        LabeledRow(label: "Project version", value: version, layout: .inline)
                    }
                    if let version = service.version {
                        LabeledRow(label: "Service version", value: version, layout: .inline)
                    }
                }
                LabeledRow(label: "PID", value: String(service.listenerProcess.pid), layout: .inline)
                LabeledRow(
                    label: "Executable",
                    value: service.listenerProcess.resolvedExecutablePath,
                    layout: .inline,
                    valueColor: Theme.pathExecutable
                )
                LabeledRow(
                    label: "Working directory",
                    value: workingDirectory,
                    layout: .inline,
                    valueColor: Theme.pathDirectory
                )
                switch service.origin {
                case .orphaned:
                    LabeledRow(
                        label: "Orphaned",
                        value: "Parent exited, nothing will stop it",
                        layout: .inline,
                        valueFont: .portDetail,
                        valueColor: Theme.warning
                    )
                case .agent(let agent):
                    LabeledRow(label: "Started by", value: agent.displayName, layout: .inline, valueFont: .portDetail)
                case .agentEnded(let agent):
                    LabeledRow(
                        label: "Started by",
                        value: "\(agent.displayName), session ended",
                        layout: .inline,
                        valueFont: .portDetail,
                        valueColor: Theme.warning
                    )
                case nil:
                    EmptyView()
                }
                if let title = state.sessionTitle(for: service) {
                    LabeledRow(label: "Session", value: title, layout: .inline, valueFont: .portDetail)
                }
                if let minutes = state.idleAlerts.idleMinutes[service.id] {
                    LabeledRow(
                        label: "Idle",
                        value: IdleWatch.duration(minutes: minutes),
                        layout: .inline,
                        valueFont: .portDetail
                    )
                }
                if let domain = service.localfoxDomain {
                    LabeledRow(label: "Localfox", value: domain, layout: .inline, valueColor: Theme.pathDirectory)
                }
                if let port = state.duplicateOriginalPorts[service.id] {
                    LabeledRow(
                        label: "Duplicate",
                        value: "The same server already runs on port \(port)",
                        layout: .inline,
                        valueFont: .portDetail,
                        valueColor: Theme.warning
                    )
                }
                if !service.secondaryPorts.isEmpty {
                    LabeledRow(
                        label: "Other ports",
                        value: service.secondaryPorts.map(String.init).joined(separator: ", "),
                        layout: .inline
                    )
                }
                if service.hasHostProcess && !showsMetrics {
                    ResidentMemoryRow(pid: service.listenerProcess.pid)
                }
                if state.canWatch(service) {
                    CardDivider()
                    watchRow
                }
            }
        }
    }

    private var watchRow: some View {
        HStack {
            Text("Notify when it stops")
                .font(.portDetail)
                .foregroundStyle(Theme.secondaryText)
            Spacer(minLength: 8)
            PreferenceCheckbox(isOn: state.watchBinding(for: service))
        }
    }

    private var inspection: some View {
        DetailCard(title: "HTTP inspection") {
            VStack(spacing: 8) {
                switch dashboard.probeResult(for: service) {
                case .success(let probe):
                    LabeledRow(
                        label: "Status",
                        value: nil,
                        badge: TintedBadge(
                            text: HTTPStatusStyle.text(probe.statusCode),
                            tint: HTTPStatusStyle.tint(probe.statusCode)
                        )
                    )
                    LabeledRow(label: "Page title", value: probe.title, valueFont: .portDetail)
                    if let location = probe.location {
                        LabeledRow(label: "Redirects to", value: location)
                    }
                    LabeledRow(label: "Server header", value: probe.server)
                    LabeledRow(label: "Response latency", value: HTTPStatusStyle.milliseconds(probe.latency))
                case .failure(let message):
                    Text(message)
                        .font(.portDetail)
                        .foregroundStyle(Theme.danger)
                        .frame(maxWidth: .infinity, alignment: .leading)
                case nil:
                    Text("Not inspected yet. Portfox never probes a server on its own.")
                        .font(.portDetail)
                        .foregroundStyle(Theme.tertiaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                probeButton
            }
        }
    }

    private var probeButton: some View {
        HStack {
            Spacer(minLength: 0)
            ActionButton(symbol: "waveform.path.ecg", label: dashboard.isProbing(service) ? "Inspecting…" : inspectLabel) {
                Task {
                    await dashboard.runProbe(for: service)
                    if case .success(let probe) = dashboard.probeResult(for: service) {
                        state.health.record(probe, for: service)
                    }
                }
            }
            .disabled(dashboard.isProbing(service))
        }
        .padding(.top, 2)
    }

    private var inspectLabel: String {
        dashboard.probeResult(for: service) == nil ? "Inspect" : "Inspect again"
    }

    private var workingDirectory: String? {
        guard let path = service.listenerProcess.workingDirectory else { return nil }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}
