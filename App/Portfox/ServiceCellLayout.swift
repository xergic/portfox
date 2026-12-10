import Foundation

/// Which fact leads a service cell. Applied in both the popover and the
/// dashboard, so a project-first user never sees a framework-first row.
enum ServiceCellLayout: String, CaseIterable, Sendable {
    case serviceFirst
    case projectFirst

    var displayName: String {
        switch self {
        case .serviceFirst: "Service"
        case .projectFirst: "Project"
        }
    }
}

/// How a row names the agent that started it. The mark is the default because
/// "Claude Code · ended" took a compact row's room for the version and pushed
/// long service names onto a second line.
enum AgentBadgeStyle: String, CaseIterable, Sendable {
    case icon
    case name

    var displayName: String {
        switch self {
        case .icon: "Icon"
        case .name: "Name"
        }
    }
}
