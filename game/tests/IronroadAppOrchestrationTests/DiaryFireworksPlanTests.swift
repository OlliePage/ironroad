import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Testing
@testable import IronroadAppOrchestration

/// The iPad's show is the iPhone's, spark for spark, flown further.
@Suite("Diary celebration: fireworks")
struct DiaryFireworksPlanTests {
    private static let screen = CGSize(width: 402, height: 874)
    private static let coin = CGPoint(x: 201, y: 210)
    private static let big = DiaryCelebrationHeroTimeline(isBig: true, chatCharacters: 80, secondLineCharacters: 40)
    private static let small = DiaryCelebrationHeroTimeline(isBig: false, chatCharacters: 80)

    private static func shows(_ coin: CGPoint, _ screen: CGSize, _ reach: DiaryFireworksPlan.Reach) -> [FireworksScript] {
        [DiaryFireworksPlan.tier(coin: coin, screen: screen, timeline: small, reach: reach),
         DiaryFireworksPlan.eliteOrDiary(coin: coin, screen: screen, timeline: big, reach: reach),
         DiaryFireworksPlan.catchUp(centre: coin, screen: screen, reach: reach),
         DiaryFireworksPlan.task(box: CGPoint(x: 350, y: 400), coin: coin, rowIndex: 2, pageCount: 3,
                                 isLastOfSession: true, isLaterPage: true, screen: screen, reach: reach)]
    }

    /// Every figure of every spark, folded into one number.
    private static func print(of script: FireworksScript) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        func fold(_ value: Double) {
            // A hundredth of a point or a millisecond, so a last-place rounding
            // difference between two Macs is not a different show.
            hash = (hash ^ UInt64(bitPattern: Int64((value * 100).rounded()))) &* 0x0000_0100_0000_01B3
        }
        for p in script.particles {
            [p.t0, p.x0, p.y0, p.vx * 1_000, p.vy * 1_000, p.life, p.drag * 1_000, p.gravity * 1_000_000, p.size,
             Double(p.colour), Double(p.trail), p.phase, p.twinkle ? 1 : 0, p.confetti ? 1 : 0, p.front ? 1 : 0,
             p.splits ? 1 : 0].forEach(fold)
        }
        for f in script.flashes { [f.t0, f.x, f.y, f.life, f.radius, f.front ? 1 : 0].forEach(fold) }
        for r in script.rockets { [r.t0, r.x0, r.y0, r.x1, r.y1, r.duration].forEach(fold) }
        return hash
    }

    /// Taken from the show as it was before the iPad had one of its own.
    @Test("An iPhone's fireworks are the ones it has always had")
    func iPhone() {
        #expect(Self.shows(Self.coin, Self.screen, .init()).map(Self.print) 
            == [17_584_223_882_069_778_926, 2_838_223_627_758_022_370, 3_682_112_979_736_682_287, 16_087_112_607_175_214_177])
    }

    @Test("An iPad's sparks keep their times, sizes and colours, and only fly further")
    func iPad() {
        let window = CGSize(width: 834, height: 1_210)
        let phone = Self.shows(Self.coin, Self.screen, .init())
        let pad = Self.shows(CGPoint(x: 417, y: 300), window, .init(scale: 1.7))
        for (phone, pad) in zip(phone, pad) {
            #expect(pad.particles.count >= phone.particles.count)
            #expect(abs(pad.endMS - phone.endMS) < 0.001)
            for (a, b) in zip(phone.particles, pad.particles) {
                #expect(a.t0 == b.t0 && a.life == b.life && a.size == b.size && a.colour == b.colour)
            }
        }
    }

    @Test("Turning the iPad moves the show with its crest and draws the same sparks")
    func turned() {
        let upright = DiaryFireworksPlan.eliteOrDiary(coin: CGPoint(x: 417, y: 300), screen: CGSize(width: 834, height: 1_210),
                                                      timeline: Self.big, reach: .init(scale: 1.7))
        let turned = DiaryFireworksPlan.eliteOrDiary(coin: CGPoint(x: 309, y: 330), screen: CGSize(width: 1_210, height: 834),
                                                     timeline: Self.big, reach: .init(scale: 1.5, acrossWindow: true))
        #expect(zip(upright.particles, turned.particles).allSatisfy { $0.t0 == $1.t0 && $0.life == $1.life && $0.colour == $1.colour })
        #expect(abs(upright.endMS - turned.endMS) < 0.001)
        #expect(turned.rockets[0].x1 == 309 && turned.rockets[0].y1 == 330)
        #expect(turned.rockets.contains { $0.x1 > 605 }, "some open over the words' half")
        #expect(upright.rockets.allSatisfy { abs($0.x1 - 417) < 200 })
    }
}
