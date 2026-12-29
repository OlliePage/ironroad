import Foundation
import IronroadCore

/// The three sizes every reward celebrates at (celebrations spec). The
/// beats reuse the diary's type so the one Core Haptics player plays both.
public enum CelebrationSize: Sendable, CaseIterable {
    case small, medium, large

    public static func forLamp(_ grade: LampGrade) -> CelebrationSize {
        switch grade {
        case .lesser, .standard: .small
        case .greater: .medium
        case .radiant: .large
        }
    }
}

public enum CelebrationHaptics {
    /// A level lost: one dull blow with no edge to it, and what is left of it going down.
    public static let levelLost: [DiaryCelebrationHapticBeat] = [
        .init(atMS: 0, intensity: 1, sharpness: 0),
        .init(atMS: 40, intensity: 0.45, sharpness: 0, kind: .continuous(durationMS: 380)),
    ]

    public static func beats(for size: CelebrationSize) -> [DiaryCelebrationHapticBeat] {
        switch size {
        case .small:
            return [.init(atMS: 0, intensity: 0.4, sharpness: 0.6)]
        case .medium:
            return [.init(atMS: 0, intensity: 0.6, sharpness: 0.5), .init(atMS: 120, intensity: 0.9, sharpness: 0.4)]
        case .large:
            let build: [DiaryCelebrationHapticBeat] = (0..<5).map { tap in
                .init(atMS: tap * 70, intensity: 0.3 + Double(tap) * 0.125, sharpness: 0.6)
            }
            return build + [
                .init(atMS: 420, intensity: 1.0, sharpness: 0.3),
                .init(atMS: 440, intensity: 0.4, sharpness: 0.2, kind: .continuous(durationMS: 1400)),
            ]
        }
    }

    public static func systemSoundID(for size: CelebrationSize) -> UInt32? {
        switch size {
        case .small: nil
        case .medium: 1057
        case .large: 1025
        }
    }
}
