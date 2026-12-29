import Foundation

/// Why an authenticated read from the server did not produce a result.
///
/// The app's own error type lives outside this dependency-free target, so the
/// caller maps its errors into these four; cancellation is never one of them.
public enum ServerReadFailure: Sendable, Equatable, CaseIterable {
    /// The request never got an answer: offline, timed out, or the connection
    /// dropped (iOS drops in-flight requests when the phone locks).
    case unreachable
    /// This device is not signed in, as far as the server knows.
    case unauthorised
    /// The server answered with an error status.
    case serverError
    /// The server answered, but not in a form this build can read.
    case unreadable

    /// Worth one more attempt: each of these can clear within a second.
    var isTransient: Bool {
        switch self {
        case .unreachable, .serverError: true
        case .unauthorised, .unreadable: false
        }
    }

    public var trainingHistoryMessage: String {
        switch self {
        case .unreachable:
            "Couldn't reach the server, so training history wasn't updated. Check your connection and try again."
        case .unauthorised:
            "You're not signed in, so training history wasn't updated. Sign in with Apple in Settings → Connection."
        case .serverError:
            "The server had a problem loading training history. Try again shortly."
        case .unreadable:
            "Training history arrived in a form this version of the app can't read. Updating the app should fix it."
        }
    }
}

/// One read with the refresh rules every screen should share (September 2026,
/// Biceps showed "couldn't be updated" over rows it had just loaded while the
/// server logged no failure): a cancelled read is not a failure, and a dropped
/// connection or server error gets one more attempt before it is reported.
public enum ServerReadRefresh {
    public enum Outcome<Value: Sendable>: Sendable {
        case loaded(Value)
        /// The screen stopped wanting the answer: it disappeared, or a newer
        /// refresh replaced this one. Nothing should be shown.
        case cancelled
        case failed(ServerReadFailure)
    }

    public static let retryDelay: Duration = .seconds(1)

    public static func perform<Value: Sendable>(
        isolation: isolated (any Actor)? = #isolation,
        sleep: (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        classify: (any Error) -> ServerReadFailure,
        read: () async throws -> Value
    ) async -> Outcome<Value> {
        var retried = false
        while true {
            do {
                return .loaded(try await read())
            } catch {
                // URLSession reports a cancelled task as a transport error, so
                // the task's own flag is the reliable signal.
                if Task.isCancelled || error is CancellationError { return .cancelled }
                let failure = classify(error)
                guard failure.isTransient, !retried else { return .failed(failure) }
                retried = true
                do { try await sleep(retryDelay) } catch { return .cancelled }
                if Task.isCancelled { return .cancelled }
            }
        }
    }
}

extension ServerReadRefresh.Outcome: Equatable where Value: Equatable {}
