import Foundation

/// Resolves only exact identities. Older awards used random UUIDs, so the
/// persisted sample-to-award mapping takes precedence over the stable format.
public enum MindfulAwardIdentity {
    public static func sampleID(awardID: String, creditedSessions: [String: String]) -> String? {
        let matches = creditedSessions.filter { $0.value == awardID }.map(\.key)
        if !matches.isEmpty {
            guard matches.count == 1 else { return nil }
            return UUID(uuidString: matches[0])?.uuidString.lowercased()
        }
        guard awardID.hasPrefix("derived-") else { return nil }
        return UUID(uuidString: String(awardID.dropFirst("derived-".count)))?.uuidString.lowercased()
    }
}
