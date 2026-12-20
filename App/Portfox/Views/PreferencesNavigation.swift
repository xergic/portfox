import SwiftUI

/// Categories stay independent of the live controls so navigation also renders in snapshots.
enum PreferencesCategory: String, CaseIterable {
    case general
    case appearance
    case discovery
    case filtering
    case warnings
    case applications
    case agents

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .discovery: "Discovery"
        case .filtering: "Filtering"
        case .warnings: "Warnings"
        case .applications: "Applications"
        case .agents: "Agents"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintbrush"
        case .discovery: "dot.radiowaves.left.and.right"
        case .filtering: "line.3.horizontal.decrease"
        case .warnings: "bell"
        case .applications: "app.badge"
        case .agents: "terminal"
        }
    }
}

/// A toolbar shared by all settings pages, including the direct Agents shortcut.
struct PreferencesToolbar: View {
    @Binding var selection: PreferencesCategory

    var body: some View {
        HStack(spacing: 4) {
            ForEach(PreferencesCategory.allCases, id: \.self) { category in
                let selected = selection == category
                Button {
                    selection = category
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: category.symbol)
                            .font(.system(size: 19, weight: .medium))
                            .frame(height: 23)
                        Text(category.title)
                            .font(.system(size: 12, weight: selected ? .medium : .regular))
                            .lineLimit(1)
                    }
                    .foregroundStyle(selected ? Theme.accentText : Theme.primaryText)
                    .frame(maxWidth: 90)
                    .frame(height: 52)
                    .background(selected ? Theme.cardHover : .clear, in: RoundedRectangle.row)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity)
        .background(Theme.toolbarBackground)
    }
}

extension PreferencesSheet {
    enum Page {
        case preferences, ignored
    }
}
