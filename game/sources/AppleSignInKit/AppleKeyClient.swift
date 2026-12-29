import AsyncHTTPClient
import Foundation
import IronroadServer

/// The calls the server makes to Apple: one for the public keys it signs its
/// notes with, and two when a player deletes their account.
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

    /// The same rules for a form (`AppleRemoval`).
    public func send(_ form: AppleRemoval.Form) async throws -> ApplePublicKeys.Response {
        var request = HTTPClientRequest(url: form.url.absoluteString)
        request.method = .POST
        request.headers.add(name: "Content-Type", value: "application/x-www-form-urlencoded")
        request.body = .bytes(form.body)
        let response = try await client.execute(request, timeout: .seconds(form.timeLimit.components.seconds))
        let body = try await response.body.collect(upTo: form.maximumAnswerBytes)
        return ApplePublicKeys.Response(status: Int(response.status.code), body: Data(body.readableBytesView))
    }

    public func shutdown() async throws { try await client.shutdown() }
}
