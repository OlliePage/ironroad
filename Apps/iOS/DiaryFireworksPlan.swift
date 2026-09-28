import IronroadCore
import SwiftUI

/// Burst recipes per event (DESIGN.md §1 table and §3 beat sheets). Counts
/// and colours are approximate against the prototype's own — the exact
/// numbers are read off `prototype.html`'s `shot(...)` calls in `beatsTier`/
/// `beatsDiary` — kept here rather than in the pure orchestration target
/// since `Color` and screen placement are presentation, not business logic.
enum DiaryFireworksPlan {
    private static let gold = Color(red: 0.95, green: 0.78, blue: 0.25)
    private static let orange = Color(red: 0.94, green: 0.55, blue: 0.2)
    private static let green = Color(red: 0.35, green: 0.85, blue: 0.5)
    private static let cream = Color(red: 0.95, green: 0.9, blue: 0.78)
    private static let mixed = Color(red: 0.9, green: 0.7, blue: 0.9)

    static func bursts(for intensity: DiaryCelebrationIntensity) -> [DiaryFireworksBurst] {
        switch intensity {
        case .task: []
        case .tier: tierBursts()
        case .eliteOrDiary: eliteOrDiaryBursts()
        case .catchUp: catchUpBursts()
        }
    }

    /// A single task's box pop and the small coin ring: DESIGN.md §1,
    /// "about 40" particles, ~550 ms.
    static func taskPop(rowIndex: Int, pageCount: Int, isLastOfSession: Bool, at origin: CGPoint) -> [DiaryFireworksBurst] {
        let scale = pageCount <= 1 ? 1 : rowIndex + 2
        var bursts: [DiaryFireworksBurst] = [
            .init(id: 0, atMS: 0, dx: origin.x, dy: origin.y, shape: .ring, particleCount: 16 + scale * 6,
                 color: gold, lifeMS: 550, particleSize: 4)
        ]
        if isLastOfSession {
            bursts.append(.init(id: 1, atMS: 150, dx: origin.x, dy: origin.y, shape: .ring,
                                particleCount: 30, color: cream, lifeMS: 650, particleSize: 5))
            bursts.append(.init(id: 2, atMS: 220, dx: 0, dy: -30, shape: .crackle,
                                particleCount: 70, color: mixed, lifeMS: 1_000, particleSize: 4))
        }
        return bursts
    }

    private static func tierBursts() -> [DiaryFireworksBurst] {
        [
            .init(id: 0, atMS: 1_000, dx: 0, dy: 0, shape: .ring, particleCount: 140, color: gold, lifeMS: 1_700, particleSize: 5),
            .init(id: 1, atMS: 1_250, dx: -112, dy: -58, shape: .peony, particleCount: 120, color: orange, lifeMS: 1_600, particleSize: 5),
            .init(id: 2, atMS: 1_450, dx: 112, dy: -64, shape: .ring, particleCount: 120, color: green, lifeMS: 1_600, particleSize: 5),
            .init(id: 3, atMS: 1_650, dx: 0, dy: -100, shape: .crackle, particleCount: 120, color: mixed, lifeMS: 1_600, particleSize: 5),
            .init(id: 4, atMS: 1_850, dx: -92, dy: 30, shape: .peony, particleCount: 110, color: gold, lifeMS: 1_500, particleSize: 5),
            .init(id: 5, atMS: 2_050, dx: 92, dy: 26, shape: .ring, particleCount: 110, color: cream, lifeMS: 1_500, particleSize: 5)
        ]
    }

    private static func eliteOrDiaryBursts() -> [DiaryFireworksBurst] {
        [
            .init(id: 0, atMS: 1_000, dx: 0, dy: 0, shape: .doubleRing, particleCount: 180, color: gold, lifeMS: 2_000, particleSize: 6),
            .init(id: 1, atMS: 1_150, dx: -115, dy: -55, shape: .peony, particleCount: 150, color: orange, lifeMS: 1_800, particleSize: 6),
            .init(id: 2, atMS: 1_300, dx: 115, dy: -62, shape: .doubleRing, particleCount: 150, color: green, lifeMS: 1_800, particleSize: 6),
            .init(id: 3, atMS: 1_450, dx: 0, dy: -105, shape: .willow, particleCount: 170, color: gold, lifeMS: 1_800, particleSize: 6),
            .init(id: 4, atMS: 1_600, dx: -95, dy: 28, shape: .crackle, particleCount: 150, color: mixed, lifeMS: 1_700, particleSize: 6),
            .init(id: 5, atMS: 1_750, dx: 95, dy: 24, shape: .crackle, particleCount: 150, color: mixed, lifeMS: 1_700, particleSize: 6),
            .init(id: 6, atMS: 1_900, dx: -45, dy: -85, shape: .ring, particleCount: 140, color: cream, lifeMS: 1_700, particleSize: 6),
            .init(id: 7, atMS: 2_050, dx: 50, dy: -88, shape: .ring, particleCount: 140, color: orange, lifeMS: 1_700, particleSize: 6),
            .init(id: 8, atMS: 2_300, dx: 0, dy: -60, shape: .rain, particleCount: 260, color: gold, lifeMS: 2_200, particleSize: 5),
            .init(id: 9, atMS: 2_300, dx: 0, dy: 0, shape: .doubleRing, particleCount: 210, color: gold, lifeMS: 2_100, particleSize: 6),
            .init(id: 10, atMS: 2_390, dx: -105, dy: -40, shape: .crackle, particleCount: 110, color: mixed, lifeMS: 1_600, particleSize: 6),
            .init(id: 11, atMS: 2_480, dx: 0, dy: -115, shape: .crackle, particleCount: 110, color: mixed, lifeMS: 1_600, particleSize: 6),
            .init(id: 12, atMS: 2_570, dx: 105, dy: -40, shape: .crackle, particleCount: 110, color: mixed, lifeMS: 1_600, particleSize: 6)
        ]
    }

    private static func catchUpBursts() -> [DiaryFireworksBurst] {
        [.init(id: 0, atMS: 0, dx: 0, dy: 0, shape: .ring, particleCount: 90, color: gold, lifeMS: 1_200, particleSize: 5)]
    }
}
