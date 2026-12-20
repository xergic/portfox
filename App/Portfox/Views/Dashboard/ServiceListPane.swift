import PortfoxKit
import SwiftUI

struct ServiceListPane: View {
    @Environment(AppState.self) private var state
    @Bindable var dashboard: DashboardState
    let scrolls: Bool

    var body: some View {
        VStack(spacing: 0) {
            // Reserve the drag area and the standard window controls.
            Color.clear.frame(height: 44)
            if scrolls {
                ScrollView { navigation }
            } else {
                navigation
            }
            Spacer(minLength: 0)
            Text("\(state.result.allSockets.count) active listeners")
                .font(.portCaption)
                .foregroundStyle(Theme.secondaryText)
                .padding(.vertical, 8)
            UpdateBanner()
            Divider()
            HStack(spacing: 7) {
                AppIconView(size: 21)
                Text(AppInfo.name).font(.portName)
                Spacer()
                IconButton(symbol: "terminal", help: "Agent integrations") { state.presentedSheet = .agents }
                IconButton(symbol: "slider.horizontal.3", help: "Preferences") { state.presentedSheet = .preferences }
            }
            .padding(12)
        }
        .background {
            if scrolls { SidebarMaterial() } else { Theme.sidebarBackground }
        }
    }

    private var navigation: some View {
        let result = state.result
        return VStack(alignment: .leading, spacing: 2) {
            heading("Library")
            item(.all, "list.bullet", result.services.count)
            item(.development, "folder", result.groups.reduce(0) { $0 + $1.services.count })
            if !state.hidesDaemons {
                item(.infrastructure, "server.rack", result.standalone.count)
            }
            item(.leftBehind, "exclamationmark.triangle", state.leftBehindServices.count)
            if state.showAllListeners {
                item(.system, "gearshape.2", result.services.filter { $0.classification == .systemNoise }.count)
            }
            if state.hasRunningIgnoredServices {
                item(.ignored, "eye.slash", state.ignoredResult.services.count)
            }
            if !result.groups.isEmpty {
                heading("Projects")
                ForEach(result.groups) { group in
                    item(.project(group.id), state.isPinned(group) ? "pin.fill" : "folder", group.services.count, title: group.project.name)
                        .help(group.project.displayPath)
                        .contextMenu {
                            Button(state.isPinned(group) ? "Unpin" : "Pin to Top") { state.togglePin(group) }
                            Button("Reveal in Finder") { state.reveal(group.project.root) }
                        }
                }
            }
            heading("Categories")
            item(.web, "globe", result.services.filter { $0.type.category == .web }.count)
            item(.api, "terminal", result.services.filter { $0.type.category == .api || $0.type.category == .tooling }.count)
        }
        .padding(.horizontal, 9)
    }

    private func heading(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .groupLabelStyle()
            .padding(.leading, 9)
            .padding(.top, 10)
            .padding(.bottom, 4)
    }

    private func item(_ scope: DashboardState.Scope, _ symbol: String, _ count: Int, title: String? = nil) -> some View {
        let selected = dashboard.scope == scope
        return Button {
            dashboard.scope = scope
            dashboard.search = ""
            dashboard.selectedServiceID = nil
        } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .frame(width: 17)
                    .foregroundStyle(scope == .leftBehind ? Theme.warning : Theme.accent)
                Text(title ?? scope.title(in: state.result))
                    .fontWeight(selected ? .medium : .regular)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 2)
                Text(String(count))
                    .font(.portDetail.monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
            }
            .font(.system(size: 13))
            .foregroundStyle(Theme.primaryText)
            .padding(.horizontal, 9)
            .frame(height: 32)
            .background(selected ? Theme.sidebarSelection : .clear, in: RoundedRectangle.row)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ErrorBanner: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.system(size: 11))
            .foregroundStyle(Theme.danger)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.Metrics.controlRadius, style: .continuous)
                    .fill(Theme.danger.opacity(0.12))
            )
    }
}

enum ByteFormat {
    static func short(_ bytes: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useGB]
        formatter.countStyle = .memory
        return formatter.string(fromByteCount: Int64(bytes))
    }
}

/// The sidebar's vibrancy, which `ImageRenderer` cannot draw.
private struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
