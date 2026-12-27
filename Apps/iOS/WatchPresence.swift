import WatchConnectivity

/// The Watch beside this iPhone, as WatchConnectivity last said.
struct WatchPresence: Equatable {
    let isPaired: Bool
    let hasIronroad: Bool
}

extension ConnectionSettings {
    /// Nil until the session has started. That is "not known", never "no Watch".
    var watchPresence: WatchPresence? {
        guard let session = connectivitySession, session.activationState == .activated else { return nil }
        return .init(isPaired: session.isPaired, hasIronroad: session.isWatchAppInstalled)
    }
}
