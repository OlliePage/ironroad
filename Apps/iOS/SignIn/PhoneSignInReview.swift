import Foundation

extension PhoneSignIn.Services {
    /// The real Apple and the real server, except in a launch kept apart from
    /// both for a screen test or a review.
    static var forThisLaunch: PhoneSignIn.Services {
        #if DEBUG
            if DeveloperLaunchMode.isIsolated { return .review() }
        #endif
        return .live
    }

    #if DEBUG
        /// Behaves as it would for a friend: the first sign-in waits and the
        /// second is let in. It sends nothing.
        static func review() -> PhoneSignIn.Services {
            let server = ReviewServer()
            return PhoneSignIn.Services(
                askApple: { _ in AppleNote(identityToken: "review-note", user: "review-user") },
                hasLeftApple: { _ in false },
                post: { _ in { path, _, _ in await server.answer(path) } })
        }

        private actor ReviewServer {
            private var signIns = 0

            func answer(_ path: String) -> (status: Int, body: Data) {
                switch path {
                case "/auth/apple/challenge":
                    return (200, Data(#"{"schemaVersion":1,"nonce":"review-nonce","ticket":"review-ticket"}"#.utf8))
                case "/auth/apple/sign-in":
                    signIns += 1
                    guard signIns > 1 else {
                        return (202, Data(#"{"schemaVersion":1,"status":"waiting","words":["amber","otter"]}"#.utf8))
                    }
                    let tag = String(repeating: "a1", count: 32)
                    return (200, Data((#"{"schemaVersion":1,"status":"signedIn","accountTag":""# + tag
                        + #"","readKey":"irk1_review-read","appWriteKey":"irk1_review-write","#
                        + #""notificationWriteKey":"irk1_review-notice"}"#).utf8))
                default:
                    return (204, Data())
                }
            }
        }
    #endif
}
