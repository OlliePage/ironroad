import Foundation
import IronroadServer

/// The transport seam is intentionally narrower than APNSwift. Tests can
/// inspect complete wire intent without opening a connection to Apple.
public protocol APNsTransport: Sendable {
    func send(_ request: APNsTransportRequest) async throws -> APNsTransportResponse
    func shutdown() async throws
}

public struct APNsTransportResponse: Sendable, Equatable,
    CustomStringConvertible, CustomDebugStringConvertible {
    public let status: Int
    public let reason: String?
    public let retryAfter: Date?

    public init(status: Int, reason: String? = nil, retryAfter: Date? = nil) {
        self.status = status
        self.reason = reason
        self.retryAfter = retryAfter
    }

    /// A response reason is provider-controlled and may be supplied by an
    /// injected transport, so descriptions expose only classification inputs.
    public var description: String {
        "APNsTransportResponse(status: \(status), reason: <redacted>)"
    }
    public var debugDescription: String { description }
}

/// Owns one connection per APNs environment. A provider-auth refresh replaces
/// only the affected connection, so a sandbox failure can never redirect a
/// production delivery (or vice versa).
public actor APNsProviderPool {
    public typealias Factory = @Sendable (PushEnvironment) throws -> any APNsTransport

    private var clients: [PushEnvironment: any APNsTransport]
    private let factory: Factory

    public init(factory: @escaping Factory) throws {
        self.factory = factory
        self.clients = [
            .sandbox: try factory(.sandbox),
            .production: try factory(.production)
        ]
    }

    public init(
        sandbox: any APNsTransport,
        production: any APNsTransport,
        refreshFactory: @escaping Factory
    ) {
        self.factory = refreshFactory
        self.clients = [.sandbox: sandbox, .production: production]
    }

    public func send(
        _ request: APNsTransportRequest,
        environment: PushEnvironment
    ) async throws -> APNsTransportResponse {
        guard let client = clients[environment] else {
            throw APNsProviderPoolError.missingEnvironment
        }
        return try await client.send(request)
    }

    public func refresh(environment: PushEnvironment) async throws {
        let replacement = try factory(environment)
        let old = clients.updateValue(replacement, forKey: environment)
        if let old {
            try? await old.shutdown()
        }
    }

    public func shutdown() async {
        let active = Array(clients.values)
        clients.removeAll(keepingCapacity: false)
        for client in active {
            try? await client.shutdown()
        }
    }
}

public enum APNsProviderPoolError: Error, Sendable, Equatable,
    CustomStringConvertible {
    case missingEnvironment

    public var description: String {
        "The configured APNs connection is unavailable."
    }
}
