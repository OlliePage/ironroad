import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension Notification.Name {
    /// An Ironroad server did not know one player's own key, which is `object`.
    /// It stays inside this process.
    static let serverRefusedKey = Notification.Name("uk.co.ollie.ironroad.server-refused-key")
}

#if DEBUG
/// Shut in a launch that a screen test or a review keeps apart from every
/// server (`DeveloperLaunchMode.isIsolated`). Its keys are made up, and a real
/// server's 401 to one of them signed the app out in the middle of a test.
@MainActor
enum ServerDoor {
    static var isShut = false
}
#endif

extension URLSession {
    /// The way to an Ironroad server for every request that carries a key, so
    /// that a sign-in ended there is noticed whichever screen asked. The server
    /// says 401 to a player's own key for that reason alone.
    func serverData(for request: URLRequest) async throws -> (Data, URLResponse) {
        #if DEBUG
        if await ServerDoor.isShut {
            print("Kept from a server: \(request.httpMethod ?? "GET") \(request.url?.path ?? "")")
            throw URLError(.notConnectedToInternet)
        }
        #endif
        let (data, response) = try await data(for: request)
        if let key = request.value(forHTTPHeaderField: "Authorization"), AccountTag.isPersonal(key),
           (response as? HTTPURLResponse)?.statusCode == 401 {
            NotificationCenter.default.post(name: .serverRefusedKey, object: key)
        }
        return (data, response)
    }
}
