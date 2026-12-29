import Foundation

/// Identity of the installed binary, independent of the selected server world.
struct AppBuildInfo {
    static let updateNotificationCategory = "IRONROAD_APP_UPDATE_V1"
    let version: String
    let build: String
    let revision: String?

    static var current: AppBuildInfo { AppBuildInfo(info: Bundle.main.infoDictionary ?? [:]) }

    init(info: [String: Any]) {
        version = (info["CFBundleShortVersionString"] as? String) ?? "Unknown"
        build = (info["CFBundleVersion"] as? String) ?? "Unknown"
        let candidate = info["IronroadSourceRevision"] as? String ?? ""
        revision = candidate.count == 40 && candidate.allSatisfy(\.isHexDigit) ? candidate : nil
    }

    /// The one number for a release: TestFlight, What's new and Settings all say it.
    var releaseLabel: String { "Version \(version)" }
    /// The small print under it, for finding the exact build.
    var buildLabel: String { "Build \(build) · \(sourceLabel)" }
    /// Both in one line, for a saved record.
    var versionLabel: String { "\(version) (\(build))" }
    var sourceLabel: String { revision.map { String($0.prefix(12)) } ?? "Local Xcode build" }
}
