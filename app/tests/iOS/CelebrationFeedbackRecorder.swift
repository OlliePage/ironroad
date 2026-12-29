
@testable import Ironroad

@MainActor
final class CelebrationFeedbackRecorder: CelebrationFeedbackPlaying {
    private(set) var sizes: [CelebrationSize] = []
    func celebrate(_ size: CelebrationSize) { sizes.append(size) }
}
