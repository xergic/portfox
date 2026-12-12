import PortfoxKit
import SwiftUI

/// The banner at the top of a service detail pane: icon, name, socket, and the
/// primary actions. Deliberately not a card, so the cards below it read as the
/// detail and this reads as the subject.
struct ServiceHeaderView: View {
    @Environment(AppState.self) private var state
    let service: RunningService
    var projectIconPath: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ServiceIconView(type: service.type, projectIconPath: projectIconPath, size: 36)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Theme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: 6) {
                        if let subtitle {
                            Text(subtitle)
                            Text("·")
                        }
                        Text(service.primarySocket.displayHost + ":" + String(service.port))
                            .font(.portSubtitle)
                            .fixedSize()
                    }
                    .font(.portDetail)
                    .foregroundStyle(Theme.secondaryText)
                }
                Spacer(minLength: 8)
                HealthPill(service: service)
            }
            actions
        }
        .opacity(state.isBusy(service) ? 0.5 : 1)
    }

    private var title: String {
        if state.cellLayout == .projectFirst, service.projectIdentifiesService, let project = service.project {
            return project.name
        }
        return service.displayName
    }

    private var subtitle: String? {
        guard service.projectIdentifiesService else { return service.installationSource }
        return state.cellLayout == .projectFirst ? service.displayName : service.project?.name
    }

    private var actions: some View {
        HStack(spacing: 8) {
            if service.browserURL != nil {
                ActionButton(symbol: "globe", label: "Open", isPrimary: true) {
                    state.open(service)
                }
            }
            ActionButton(symbol: "doc.on.doc", label: copyLabel, tint: Theme.primaryText) {
                state.copyURL(service)
            }
            if state.canRestart, state.relaunchableServiceIDs.contains(service.id) {
                ActionButton(symbol: "arrow.clockwise", label: "Restart", tint: Theme.primaryText) {
                    Task { await state.restart(service) }
                }
            }
            Spacer(minLength: 8)
            if service.hasHostProcess {
                stopButton
            }
        }
    }

    private var copyLabel: String { service.browserURL == nil ? "Copy Port" : "Copy URL" }

    private var stopButton: some View {
        state.isStubborn(service)
            ? ActionButton(symbol: "stop.fill", label: "Force Stop", tint: Theme.danger) {
                Task { await state.forceStop(service) }
            }
            : ActionButton(symbol: "stop.fill", label: "Stop", tint: Theme.danger) {
                Task { await state.stop(service) }
            }
    }
}
