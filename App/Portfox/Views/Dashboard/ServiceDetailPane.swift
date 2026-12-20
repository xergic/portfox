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
        VStack(alignment: .leading, spacing: 12) {
            ServiceHeaderView(service: service, projectIconPath: service.project?.iconPath)
            if let origin = service.origin, origin.isAbandoned {
                let warning: LocalizedStringKey = if let agent = origin.agent {
                    "The \(agent.displayName) session ended. \(service.displayName) is still listening on port \(String(service.port))."
                } else {
                    "The parent process exited. \(service.displayName) is still listening on port \(String(service.port))."
                }
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.portDetail).foregroundStyle(Theme.warning)
            }
            if showsMetrics {
                ServiceMetrics(pid: service.listenerProcess.pid, uptime: uptime)
            }

            metadata
            if service.localURL != nil { inspection }

            // A container's real process lives in a VM. The tree here would be
            // the forwarder's, identical on every row of the stack.
            if service.hasHostProcess {
                ProcessTreeCard(service: service)
            }
        }
    }

    private var metadata: some View {
        HStack(alignment: .top, spacing: 28) {
            VStack(spacing: 6) {
                CardDivider()
                LabeledRow(label: "Executable", value: service.listenerProcess.resolvedExecutablePath)
                if state.showsVersions, let version = service.version {
                    CardDivider()
                    LabeledRow(label: "Version", value: version)
                }
                CardDivider()
                LabeledRow(label: "Directory", value: workingDirectory)
                if state.showsVersions, service.projectIdentifiesService, let version = service.project?.version {
                    CardDivider()
                    LabeledRow(label: "Project version", value: version)
                }
            }
            .frame(maxWidth: .infinity)
            VStack(spacing: 6) {
                CardDivider()
                LabeledRow(label: "PID", value: String(service.listenerProcess.pid))
                CardDivider()
                LabeledRow(label: "Started by", value: ServiceColumn.sourceName(service))
                if service.hasHostProcess && !showsMetrics {
                    CardDivider()
                    ResidentMemoryRow(pid: service.listenerProcess.pid)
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
                        value: String(
                            localized: "The same server already runs on port \(String(port))",
                            comment: "Explanation shown for a duplicate dev server; placeholder is the original server's port number"
                        ),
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
                if state.canWatch(service) {
                    CardDivider()
                    watchRow
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var watchRow: some View {
        HStack {
            Text("Notify when it stops")
                .font(.portDetail)
                .foregroundStyle(Theme.secondaryText)
            Spacer(minLength: 8)
            Toggle("Notify when it stops", isOn: state.watchBinding(for: service))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .controlSize(.small)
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
                    HStack {
                        Text("Send a GET request to check the status, page title and response time.")
                            .font(.portDetail)
                            .foregroundStyle(Theme.secondaryText)
                        probeButton
                    }
                }
                if dashboard.probeResult(for: service) != nil { probeButton }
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

    private var inspectLabel: LocalizedStringKey {
        dashboard.probeResult(for: service) == nil ? "Inspect" : "Inspect again"
    }

    private var workingDirectory: String? {
        guard let path = service.listenerProcess.workingDirectory else { return nil }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}
