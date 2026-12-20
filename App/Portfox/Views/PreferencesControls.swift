import PortfoxKit
import SwiftUI

/// The shared chrome the preferences sheet is built from.
///
/// In its own file, because `PreferencesSheet` had grown past what one file
/// should hold. Nothing here knows a preference, only how a row looks.

struct PreferencesCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    /// Clipped, so a row's square hover fill follows the card's rounded corners
    /// and the hairline is drawn over it rather than under.
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Metrics.cardRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 0, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.background)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
    }
}

/// A titled group of rows in a card, the preferences twin of `DetailCard`.
struct PreferencesSection<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Theme.primaryText)
                .padding(.leading, 2)
            PreferencesCard(content: content)
        }
    }
}

struct PreferenceDivider: View {
    var body: some View {
        Divider()
            .padding(.horizontal, Theme.Metrics.rowPaddingH)
    }
}

struct PreferenceRow<Leading: View, Control: View>: View {
    let title: Text
    var subtitle: Text?
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder let control: () -> Control

    init(
        title: LocalizedStringKey,
        subtitle: LocalizedStringKey? = nil,
        @ViewBuilder leading: @escaping () -> Leading,
        @ViewBuilder control: @escaping () -> Control
    ) {
        self.title = Text(title)
        self.subtitle = subtitle.map { Text($0) }
        self.leading = leading
        self.control = control
    }

    init(
        verbatimTitle: String,
        verbatimSubtitle: String? = nil,
        @ViewBuilder leading: @escaping () -> Leading,
        @ViewBuilder control: @escaping () -> Control
    ) {
        self.title = Text(verbatim: verbatimTitle)
        self.subtitle = verbatimSubtitle.map { Text(verbatim: $0) }
        self.leading = leading
        self.control = control
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            leading()
            VStack(alignment: .leading, spacing: 4) {
                title
                    .font(.body)
                    .foregroundStyle(Theme.primaryText)
                if let subtitle {
                    subtitle
                        .font(.callout)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control()
                .fixedSize()
                .accessibilityLabel(title)
        }
        .padding(.horizontal, Theme.Metrics.rowPaddingH)
        .padding(.vertical, 10)
    }
}

extension PreferenceRow where Leading == EmptyView {
    init(title: LocalizedStringKey, subtitle: LocalizedStringKey? = nil, @ViewBuilder control: @escaping () -> Control) {
        self.init(title: title, subtitle: subtitle, leading: { EmptyView() }, control: control)
    }
}

/// A dropdown of installed apps.
///
/// Like every AppKit-backed control in this sheet it renders as a placeholder
/// block under `ImageRenderer`, so a snapshot shows where the choice sits but
/// never which app is chosen.
struct AppMenu: View {
    let apps: [ExternalApp]
    @Binding var selection: String?
    let fallback: LocalizedStringKey

    var body: some View {
        if apps.isEmpty {
            Text(fallback)
                .font(.portCaption)
                .foregroundStyle(Theme.tertiaryText)
        } else {
            Menu {
                ForEach(apps) { app in
                    Button(app.name) { selection = app.bundleID }
                }
            } label: {
                currentLabel
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.primaryText)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .padding(.horizontal, 8)
            .frame(height: Theme.Metrics.buttonHeight)
            .background(ControlBackground(fill: Theme.pill))
        }
    }

    /// Resolved the same way the actions resolve it, so the row cannot claim one
    /// app while Open in… launches another.
    @ViewBuilder
    private var currentLabel: some View {
        if let name = ExternalApps.resolve(selection, among: apps)?.name {
            Text(name)
        } else {
            Text(fallback)
        }
    }
}

struct PreferenceSwitch: View {
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) { EmptyView() }
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
    }
}

struct SegmentedControl<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, label: String)]
    var isEnabled = true

    var body: some View {
        Picker(selection: $selection) {
            ForEach(options, id: \.value) { option in
                Text(option.label).tag(option.value)
            }
        } label: {
            EmptyView()
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .disabled(!isEnabled)
    }
}
