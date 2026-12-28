import Foundation

/// A setup code in a link, so that a tap does the work of a paste. The iPhone's
/// own camera opens the same link from a picture of it, a QR code:
///
///     ironroad://connect?code=IRONROAD1.<payload>
///
/// **Opening one connects nothing.** Any app, page or picture can hold a link,
/// and none of them may move a player to another server. It opens
/// Settings › Connection with a button that says where it leads, and
/// `SetupCodeConnector` still asks before it replaces a connection.
///
/// It carries the same keys as the code, so it is a credential too. Both it and
/// a picture of it come from `tools/connection/setup_code.py`.
enum SetupLink {
    private static let start = "ironroad://connect?code="
    /// Many times what a code with every key needs.
    private static let longest = 2_048

    /// Meant for the connection page, whether or not there is a whole code in it.
    static func isLink(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "ironroad" && url.host()?.lowercased() == "connect"
    }

    /// The code, when the link is nothing but the code.
    static func code(in url: URL) -> String? {
        let link = url.absoluteString
        guard link.count <= longest, link.hasPrefix(start) else { return nil }
        let code = String(link.dropFirst(start.count))
        // What a code is made of. Everything else, "&" and "#" and "%" among it, was added by somebody.
        let isCode = code.unicodeScalars.allSatisfy { scalar in
            scalar.isASCII && scalar.properties.isAlphabetic || ("0"..."9").contains(scalar) || "-_.".unicodeScalars.contains(scalar)
        }
        return isCode && !code.isEmpty ? code : nil
    }
}
