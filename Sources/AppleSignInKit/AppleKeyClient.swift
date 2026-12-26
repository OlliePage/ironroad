import AsyncHTTPClient
import Foundation
import IronroadServer

/// The one call the server makes to Apple, for the public keys it signs its
/// notes with.
///
/// It has an HTTP client of its own because following a redirect is a setting of
/// the client and not of one call, and the shared client follows them. An address
/// that sent this call elsewhere could hand the server keys that are not Apple's.
public struct AppleKeyClient: Sendable {
    private let client = HTTPClient(configuration: .init(redirectConfiguration: .disallow))

    public init() {}

    /// Gives up when cancelled, and refuses an answer that is too long. Holding
    /// the whole answer to its time limit is for `ApplePublicKeys`.
    public func fetch(_ request: ApplePublicKeys.Request) async throws -> ApplePublicKeys.Response {
        let limit = request.timeLimit.components.seconds
        let response = try await client.execute(HTTPClientRequest(url: request.url.absoluteString), timeout: .seconds(limit))
        let body = try await response.body.collect(upTo: request.maximumBodyBytes)
        return ApplePublicKeys.Response(status: Int(response.status.code), body: Data(body.readableBytesView))
    }

    public func shutdown() async throws { try await client.shutdown() }
}
