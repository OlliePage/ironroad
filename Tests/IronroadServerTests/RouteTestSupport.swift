import Hummingbird
import HummingbirdTesting

@testable import IronroadServer

/// A route as the router lists it, and an address a client could call.
struct ListedRoute: Sendable, CustomStringConvertible {
    let method: HTTPRequest.Method
    let path: String
    let uri: String
    var description: String { "\(method) \(path)" }

    init(_ route: Router<BasicRequestContext>.RouteDescription) {
        let parts = route.path.components.map(\.description)
        method = route.method
        path = "/" + parts.joined(separator: "/")
        uri = "/" + parts.map { $0.hasPrefix("{") ? "test-value" : $0 }.joined(separator: "/")
    }
}

/// Everything a caller can tell two answers apart by.
struct RouteAnswer: Equatable, Sendable {
    let status: HTTPResponse.Status
    let headers: [String]
    let body: String
    let isStored: Bool

    init(_ response: TestResponse) {
        status = response.status
        headers = response.headers.map { "\($0.name): \($0.value)" }.sorted()
        body = String(buffer: response.body)
        isStored = response.headers[.cacheControl] != "no-store"
    }
}

extension CallerIdentifying {
    /// On a route that is shut to a Watch's own key, as most are. The server
    /// itself always says which.
    func identify(scope: AppAuthenticator.Scope, cost: RequestCost, header: String?) async -> CallerCheck {
        await identify(scope: scope, cost: cost, watch: nil, header: header)
    }
}
