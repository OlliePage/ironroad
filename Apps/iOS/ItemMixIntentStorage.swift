import CryptoKit
import Foundation
import IronroadCore

/// A small account-scoped recovery intent is durable before transport begins.
/// Connection addresses and credentials never enter the saved document.
struct ItemMixIntentStorage {
    let directory: URL
    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Ironroad/MixRecovery", isDirectory: true)) { self.directory = directory }
    private struct Document: Codable {
        let scopeDigest: String
        let request: ItemMixRequest?
        let requestDigest: String?
    }
    private func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    private func url(_ scope: String) -> URL { directory.appendingPathComponent(digest(Data(scope.utf8)) + ".json") }
    func load(_ scope: String) throws -> ItemMixRequest? {
        let file = url(scope)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let bytes = try Data(contentsOf: file)
        guard bytes.count <= 8_192 else { throw SkillsAPIError.malformedResponse }
        let doc = try JSONDecoder().decode(Document.self, from: bytes)
        guard doc.scopeDigest == digest(Data(scope.utf8)),
              doc.requestDigest == (try doc.request.map { digest(try APIJSONCoding.encode($0)) }) else { throw SkillsAPIError.malformedResponse }
        if let request = doc.request {
            guard UUID(uuidString: request.requestID) != nil,
                  [request.firstItemID, request.secondItemID].allSatisfy({ !$0.rawValue.isEmpty && $0.rawValue.utf8.count <= 128 }) else {
                throw SkillsAPIError.malformedResponse
            }
        }
        return doc.request
    }
    func save(_ request: ItemMixRequest?, scope: String) throws {
        let document = Document(scopeDigest: digest(Data(scope.utf8)), request: request,
            requestDigest: try request.map { digest(try APIJSONCoding.encode($0)) })
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(document).write(to: url(scope), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
