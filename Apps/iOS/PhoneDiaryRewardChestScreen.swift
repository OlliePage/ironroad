import IronroadCore
import SwiftUI

/// The diary tier's reward chest, opened on its own screen after the
/// celebration (Ollie, 28 Sep 2026: "chest only. click continue. chest
/// opens with items out of chest", reusing "the chest interface we built
/// for the random events"). The layout, type, casket, lid animation and
/// action button are the Roadwarden casket reveal's
/// (`PhoneRandomEventEncounter`'s casket and opening stages), parameterised
/// with the diary's rewards: the tier's lamp, and the Elite cosmetic when
/// there is one.
///
/// Open chest claims through the diary's idempotent claim. On success the
/// lid opens (the reveal's 0.7 s ease-out), gold light floods out of the lit
/// casket, and the rewards rise out of it one at a time, each with a light
/// tap; then "Added to your inventory." and Continue, which closes back to
/// wherever the player was. On failure the chest stays shut with a small
/// shake, the waits-in-diary line appears, and Continue closes; nothing
/// comes out.
struct PhoneDiaryRewardChestScreen: View {
    enum Outcome: Equatable { case succeeded, failed }

    let diaryName: String
    let tier: DiaryTier
    let items: [DiaryRewardItemPayload]
    let claim: () async -> Outcome
    let done: () -> Void
    var haptics: DiaryCelebrationHapticPlayer?
    /// Review screens only: show the chest as opened this long ago.
    var previewOpenedAgoMS: Int? = nil

    private enum Phase: Equatable { case closed, claiming, opened(Date), failed(Date) }
    @State private var phase: Phase = .closed
    /// Set false on disappear so a claim that finishes after the player has
    /// dismissed the screen does not fire haptics on a shut-down player.
    @State private var onScreen = false
    /// Stops the 60 fps timeline once the show is over: `animating` reads
    /// the clock, which no state change re-evaluates, so the body needs a
    /// state flip to re-read it (as PhoneDiaryCelebrationView does).
    @State private var timelinePaused = false
    @Environment(\.scenePhase) private var scenePhase

    private static let lidMS = 700.0
    private static let firstRiseMS = 750.0
    private static let spacingMS = 650.0
    private static let riseMS = 750.0
    /// What the titles above the stage and a two-reward footer below it need
    /// of the scroll area; the stage gives way so a short phone still shows
    /// the whole screen without scrolling.
    private static let stageSurroundings: CGFloat = 188

    private func riseStart(_ index: Int) -> Double { Self.firstRiseMS + Double(index) * Self.spacingMS }
    private var allOutMS: Double { riseStart(max(0, items.count - 1)) + Self.riseMS + 150 }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: timelinePaused || !animating)) { context in
            let age = openedAge(now: context.date)
            content(age: age, failAge: failedAge(now: context.date))
                .onChange(of: showFinished) { _, finished in
                    if finished { timelinePaused = true }
                }
        }
        .background(IronroadStyle.background.ignoresSafeArea())
        .foregroundStyle(IronroadStyle.cream)
        .containerIdentifier("phone.diary.chest")
        .onDisappear { onScreen = false }
        .onAppear {
            onScreen = true
            if let previewOpenedAgoMS { phase = .opened(Date().addingTimeInterval(-Double(previewOpenedAgoMS) / 1000)) }
        }
    }

    private var animating: Bool {
        guard previewOpenedAgoMS == nil, scenePhase == .active else { return false }
        switch phase {
        case .opened, .failed: return !showFinished
        default: return false
        }
    }

    private var showFinished: Bool {
        switch phase {
        case .opened(let at): return Date().timeIntervalSince(at) * 1000 >= allOutMS + 100
        case .failed(let at): return Date().timeIntervalSince(at) >= 0.6
        default: return false
        }
    }

    private func openedAge(now: Date) -> Double? {
        guard case .opened(let at) = phase else { return nil }
        if let previewOpenedAgoMS { return Double(previewOpenedAgoMS) }
        return scenePhase != .active ? 100_000 : max(0, now.timeIntervalSince(at) * 1000)
    }

    private func failedAge(now: Date) -> Double? {
        guard case .failed(let at) = phase else { return nil }
        return now.timeIntervalSince(at) * 1000
    }

    private func content(age: Double?, failAge: Double?) -> some View {
        let allOut = age.map { $0 >= allOutMS } ?? false
        return VStack(spacing: 0) {
            HStack {
                Text("IRONROAD").font(.system(.headline, design: .serif))
                Spacer()
            }
            .frame(minHeight: 44)
            .padding(.horizontal, 20)
            ScrollView {
                VStack(spacing: 18) {
                    Text("\(diaryName) Diary · \(DiaryCopy.tierName(tier))")
                        .font(.system(.subheadline, design: .serif))
                        .foregroundStyle(IronroadStyle.muted)
                    Text(DiaryCopy.rewardChestTitle(diaryName: diaryName))
                        .font(.system(.title2, design: .serif).bold())
                        .fixedSize(horizontal: false, vertical: true)
                    stage(age: age, failAge: failAge)
                        .containerRelativeFrame(.vertical) { visible, _ in
                            min(Layout.fullHeight, max(300, visible - Self.stageSurroundings))
                        }
                    footer(age: age, allOut: allOut)
                }
                .padding(.horizontal, 20).padding(.bottom, 20)
            }
            action(allOut: allOut)
                .padding(.horizontal, 20).padding(.bottom, 12)
        }
    }

    // MARK: Stage

    private func stage(age: Double?, failAge: Double?) -> some View {
        GeometryReader { proxy in
            let layout = Layout(width: proxy.size.width, height: proxy.size.height, count: items.count)
            let chest = layout.chest
            let lid = age.map { Motion.bezier(0, 0, 0.58, 1, min(1, $0 / Self.lidMS)) } ?? 0
            let shake = failAge.map { $0 < 450 ? sin($0 / 28) * 7 * (1 - $0 / 450) : 0 } ?? 0
            ZStack(alignment: .topLeading) {
                RoadwardenCasketRig(progress: lid)
                    .frame(width: chest.width, height: chest.height)
                    .offset(x: chest.minX + shake, y: chest.minY)
                if let age {
                    let from = CGPoint(x: chest.minX + chest.width * 0.48, y: chest.minY + chest.height * 0.5)
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        risingItem(item, index: index, age: age, from: from, layout: layout)
                    }
                }
            }
        }
    }

    /// One reward rising out of the opening to rest above the chest, as the
    /// reveal's lamp rises into view: small and faint at the opening, full
    /// size by the time it settles.
    @ViewBuilder
    private func risingItem(_ item: DiaryRewardItemPayload, index: Int, age: Double, from: CGPoint, layout: Layout) -> some View {
        let rest = layout.restingFrame(item.itemID, index: index)
        let target = CGPoint(x: rest.midX, y: rest.midY)
        let t = (age - riseStart(index)) / Self.riseMS
        if t >= 0 {
            let p = Motion.bezier(0.2, 0.8, 0.3, 1, min(1, t))
            let x = from.x + (target.x - from.x) * p
            let y = from.y + (target.y - from.y) * p - CGFloat(sin(min(1, t) * .pi)) * 24
            rewardArt(item, layout: layout)
                .frame(width: rest.width, height: rest.height)
                .scaleEffect(0.35 + 0.65 * p)
                .opacity(min(1, t * 4))
                .position(x: x, y: y)
        }
    }

    /// The reveal's own art for a lamp, its picture enlarged so the drawn
    /// lamp fills the frame; the celebration's pixel hood for the Mountain Hood,
    /// which has no inventory art yet; otherwise the inventory's art, trimmed
    /// to the item as an inventory slot trims it.
    @ViewBuilder
    private func rewardArt(_ item: DiaryRewardItemPayload, layout: Layout) -> some View {
        if let grade = Layout.lampGrade(item.itemID) {
            let picture = layout.lampPicture(grade)
            Image(RandomEventArtwork().lamp(for: grade)).resizable()
                .frame(width: picture.side, height: picture.side)
                .offset(picture.offset)
        } else if item.itemID == "summit_hood" {
            PixelSpriteView(sprite: .hood, scale: layout.hoodPixel)
        } else {
            ItemArtwork(itemID: ItemID(rawValue: item.itemID), fit: .slot)
        }
    }

    // MARK: Footer and action

    @ViewBuilder
    private func footer(age: Double?, allOut: Bool) -> some View {
        switch phase {
        case .failed:
            Text(DiaryCopy.claimOfflineMessage).font(.body)
                .foregroundStyle(Color(red: 1, green: 0.54, blue: 0.42))
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("phone.diary.chest.failed")
        case .opened where allOut:
            VStack(spacing: 6) {
                ForEach(items) { item in
                    Text(item.name).font(.headline)
                }
                Text(DiaryCopy.claimedIntoInventory).font(.body)
                    .accessibilityIdentifier("phone.diary.chest.added")
            }
        case .opened:
            Text(" ").font(.body)
        default:
            Text(DiaryCopy.rewardAwaits).font(.body.italic())
        }
    }

    @ViewBuilder
    private func action(allOut: Bool) -> some View {
        switch phase {
        case .closed, .claiming:
            EventAction(title: phase == .claiming ? DiaryCopy.openingChest : DiaryCopy.openChest,
                        identifier: "phone.diary.chest.open") {
                guard phase == .closed else { return }
                phase = .claiming
                Task { await open() }
            }
            .disabled(phase == .claiming)
        case .opened:
            EventAction(title: DiaryCopy.continueAction, identifier: "phone.diary.chest.continue", action: done)
                .opacity(allOut ? 1 : 0.4)
                .disabled(!allOut)
        case .failed:
            EventAction(title: DiaryCopy.continueAction, identifier: "phone.diary.chest.continue", action: done)
        }
    }

    private func open() async {
        let outcome = await claim()
        switch outcome {
        case .succeeded:
            let landings = items.indices.map { Int(riseStart($0) + Self.riseMS) }
            if onScreen {
                haptics?.play(DiaryCelebrationHaptics.chestOpenBeats(landingsMS: landings))
            }
            phase = .opened(Date())
        case .failed:
            if onScreen { haptics?.play(DiaryCelebrationHaptics.claimBeats()) }
            phase = .failed(Date())
        }
    }
}

extension PhoneDiaryRewardChestScreen {
    /// Where the chest and the rewards above it sit. Rewards are sized by
    /// their drawn artwork, not by their picture's canvas: the lamp pictures
    /// carry very different transparent margins, so one shared box left the
    /// Lesser Lamp 57 pt wide above a 280 pt chest (TestFlight, 19 Oct 2026).
    struct Layout {
        /// The size everything below is stated at. A shorter stage (small
        /// phones) scales the chest and the rewards down together.
        static let fullHeight: CGFloat = 402
        static let fullChest: CGFloat = 280
        /// The open casket's lid starts this far down its square picture.
        static let lidTop: CGFloat = 0.092
        private static let fullRewardWidth: CGFloat = 140
        private static let fullGap: CGFloat = 20
        private static let fullLidGap: CGFloat = 10
        private static let fullPixel: CGFloat = 7

        let width: CGFloat
        let height: CGFloat
        let count: Int

        private var scale: CGFloat { min(1, height / Self.fullHeight) }

        var chest: CGRect {
            let side = Self.fullChest * scale
            return CGRect(x: (width - side) / 2, y: height - side, width: side, height: side)
        }

        /// Every lamp is drawn this wide, whatever its grade; two rewards on
        /// a narrow phone share the width between them.
        var rewardWidth: CGFloat {
            let columns = CGFloat(max(1, count))
            return min(Self.fullRewardWidth * scale, (width - Self.fullGap * scale * (columns - 1)) / columns)
        }

        /// The Mountain Hood's pixel size, kept whole so its squares stay crisp.
        var hoodPixel: CGFloat { max(1, (Self.fullPixel * rewardWidth / Self.fullRewardWidth).rounded(.down)) }

        func rewardSize(_ itemID: String) -> CGSize {
            if let grade = Self.lampGrade(itemID) {
                let drawn = Self.drawnLamp(grade)
                return CGSize(width: rewardWidth, height: rewardWidth * drawn.height / drawn.width)
            }
            if itemID == "summit_hood" {
                return CGSize(width: CGFloat(PixelSprite.hood.width) * hoodPixel,
                              height: CGFloat(PixelSprite.hood.height) * hoodPixel)
            }
            return CGSize(width: rewardWidth * 0.9, height: rewardWidth * 0.9)
        }

        /// A lamp's square picture, drawn so large that the lamp in it fills
        /// its place, and moved until the lamp stands in the middle.
        func lampPicture(_ grade: RandomEventLampGrade) -> (side: CGFloat, offset: CGSize) {
            let drawn = Self.drawnLamp(grade)
            let side = rewardWidth / drawn.width
            return (side, CGSize(width: (0.5 - drawn.midX) * side, height: (0.5 - drawn.midY) * side))
        }

        /// A reward at rest: side by side, standing on one line just above
        /// the open lid.
        func restingFrame(_ itemID: String, index: Int) -> CGRect {
            let size = rewardSize(itemID)
            let spread = rewardWidth + Self.fullGap * scale
            let x = width / 2 + (CGFloat(index) - CGFloat(max(1, count) - 1) / 2) * spread
            let bottom = chest.minY + chest.height * Self.lidTop - Self.fullLidGap * scale
            return CGRect(x: x - size.width / 2, y: bottom - size.height, width: size.width, height: size.height)
        }

        static func lampGrade(_ itemID: String) -> RandomEventLampGrade? {
            RandomEventLampGrade.allCases.first { $0.itemID.rawValue == itemID }
        }

        /// The solid lamp inside its square picture, as fractions of the
        /// picture; the soft glow around the two best grades is left out so
        /// it does not make those lamps smaller. PhoneDiaryRewardChestLayoutTests
        /// measures the pictures and fails if one changes.
        static func drawnLamp(_ grade: RandomEventLampGrade) -> CGRect {
            switch grade {
            case .lesser: CGRect(x: 0.208, y: 0.333, width: 0.589, height: 0.352)
            case .standard: CGRect(x: 0.130, y: 0.240, width: 0.746, height: 0.496)
            case .greater: CGRect(x: 0.069, y: 0.159, width: 0.858, height: 0.634)
            case .radiant: CGRect(x: 0.108, y: 0.134, width: 0.785, height: 0.643)
            }
        }
    }
}
