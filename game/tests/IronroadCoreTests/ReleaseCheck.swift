import Foundation
import Testing

extension Trait where Self == ConditionTrait {
    /// For a scan of the code that finds a matter of looks or of tidiness: nothing it finds can lose a player's
    /// history or stop the app, so a release does not wait for it. Only `tools/scripts/test.sh --release` leaves these
    /// out; the day's full run, `./tools/scripts/test.sh` and a run by name have them all.
    static func notBeforeARelease(_ why: Comment) -> Self {
        .disabled(if: ProcessInfo.processInfo.environment["RELEASE_CHECK"] != nil, why)
    }
}
