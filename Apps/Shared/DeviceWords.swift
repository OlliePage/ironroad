import Foundation

/// What to call the machine the app is running on, in a sentence a player reads.
///
/// It asks the hardware. The width of the window and the system's own idea of
/// the device both change under the app: a folding iPhone opened flat is as
/// wide as an iPad and is still a phone.
public enum DeviceWords {
    /// "iPhone", "iPad" or "Apple Watch".
    public static let kind = kind(ofModel: model)

    /// Apple's own name for the hardware, such as `iPhone18,1`.
    static let model = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? machine

    /// The same, in the sentences that have always said "phone".
    public static let plainKind = plainKind(kind)

    static func kind(ofModel model: String) -> String {
        if model.hasPrefix("iPad") { return "iPad" }
        return model.hasPrefix("Watch") ? "Apple Watch" : "iPhone"
    }

    static func plainKind(_ kind: String) -> String { kind == "iPhone" ? "phone" : kind }

    private static var machine: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
