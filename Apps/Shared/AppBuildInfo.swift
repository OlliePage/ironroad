import Foundation

/// Identity of the installed binary, independent of the selected server world.
struct AppBuildInfo {
    static let updateNotificationCategory = "IRONROAD_APP_UPDATE_V1"
    let version: String
    let build: String
    let revision: String?
    /// Where the privacy policy is on the web. Until it is published there is none, and no link.
    let privacyPolicy: URL?

    static var current: AppBuildInfo { AppBuildInfo(info: Bundle.main.infoDictionary ?? [:]) }

    init(info: [String: Any]) {
        version = (info["CFBundleShortVersionString"] as? String) ?? "Unknown"
        build = (info["CFBundleVersion"] as? String) ?? "Unknown"
        let candidate = info["IronroadSourceRevision"] as? String ?? ""
        revision = candidate.count == 40 && candidate.allSatisfy(\.isHexDigit) ? candidate : nil
        privacyPolicy = (info["IronroadPrivacyPolicy"] as? String).flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
    }

    var versionLabel: String { "\(version) (\(build))" }
    var sourceLabel: String { revision.map { String($0.prefix(12)) } ?? "Local Xcode build" }
}
