import Foundation

enum AppInfo {
    static let name = "Portfox"
    static let summary = String(
        localized: "Shows what is listening on your local ports.",
        comment: "Tagline shown in the About window"
    )
    static let author = "Ondra Kandera"
    static let repositoryURL = URL(string: "https://github.com/xergic/portfox")!

    static let versionLabel = "v\(version)"
    static let fullVersionLabel = String(
        localized: "Version \(version) (\(build))",
        comment: "Version and build number in the About window; first placeholder is marketing version, second is build number"
    )

    /// `$(MARKETING_VERSION)`, which the release workflow overrides from the git tag.
    private static let version = string(for: "CFBundleShortVersionString")
    private static let build = string(for: "CFBundleVersion")

    private static func string(for key: String) -> String {
        Bundle.main.infoDictionary?[key] as? String ?? "—"
    }
}
