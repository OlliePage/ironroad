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
/// comes out. Reduce Motion opens the lid without the swing and shows the
/// rewards without the rise, as the reveal does.
struct PhoneDiaryRewardChestScreen: View {
    enum Outcome: Equatable { case succeeded, failed }

    let diaryName: String
    let tier: DiaryTier
    let items: [DiaryRewardItemPayload]
    let reduceMotion: Bool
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
    @AccessibilityFocusState private var headingFocused: Bool
    @Environment(\.scenePhase) private var scenePhase

    private static let lidMS = 700.0
    private static let firstRiseMS = 750.0
    private static let spacingMS = 650.0
    private static let riseMS = 750.0
    private static let stageHeight: CGFloat = 360
    private static let chestSize: CGFloat = 280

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
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.diary.chest")
        .onDisappear { onScreen = false }
        .onAppear {
            onScreen = true
            headingFocused = true
            if let previewOpenedAgoMS { phase = .opened(Date().addingTimeInterval(-Double(previewOpenedAgoMS) / 1000)) }
        }
    }

    private var animating: Bool {
        guard previewOpenedAgoMS == nil, scenePhase == .active, !reduceMotion else { return false }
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
        // Reduce Motion has no rise to wait for: the rewards, their names
        // and Continue are all there as soon as the lid opens.
        if reduceMotion { return 100_000 }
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
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($headingFocused)
                    stage(age: age, failAge: failAge)
                        .frame(height: Self.stageHeight)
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
            let width = proxy.size.width
            let chestOrigin = CGPoint(x: (width - Self.chestSize) / 2, y: Self.stageHeight - Self.chestSize)
            let lid = age.map { reduceMotion ? 1 : Motion.bezier(0, 0, 0.58, 1, min(1, $0 / Self.lidMS)) } ?? 0
            let shake = failAge.map { $0 < 450 && !reduceMotion ? sin($0 / 28) * 7 * (1 - $0 / 450) : 0 } ?? 0
            ZStack(alignment: .topLeading) {
                RoadwardenCasketRig(progress: lid, reduceMotion: reduceMotion)
                    .frame(width: Self.chestSize, height: Self.chestSize)
                    .offset(x: chestOrigin.x + shake, y: chestOrigin.y)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(age == nil ? "Reward chest, closed" : "Reward chest, open")
                if let age {
                    let from = CGPoint(x: chestOrigin.x + Self.chestSize * 0.48, y: chestOrigin.y + Self.chestSize * 0.5)
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        risingItem(item, index: index, age: age, from: from, width: width)
                    }
                }
            }
        }
    }

    /// One reward rising out of the opening to rest above the chest, as the
    /// reveal's lamp rises into view: small and faint at the opening, full
    /// size by the time it settles.
    @ViewBuilder
    private func risingItem(_ item: DiaryRewardItemPayload, index: Int, age: Double, from: CGPoint, width: CGFloat) -> some View {
        let count = CGFloat(items.count)
        let spread: CGFloat = 118
        let target = CGPoint(x: width / 2 + (CGFloat(index) - (count - 1) / 2) * spread, y: 62)
        let t = reduceMotion ? 1 : (age - riseStart(index)) / Self.riseMS
        if t >= 0 {
            let p = Motion.bezier(0.2, 0.8, 0.3, 1, min(1, t))
            let x = from.x + (target.x - from.x) * p
            let y = from.y + (target.y - from.y) * p - CGFloat(sin(min(1, t) * .pi)) * 24
            VStack(spacing: 0) {
                rewardArt(item).frame(width: 96, height: 96)
            }
            .scaleEffect(0.35 + 0.65 * p)
            .opacity(min(1, t * 4))
            .position(x: x, y: y)
            .accessibilityLabel(item.name)
        }
    }

    /// The reveal's own art for a lamp; the celebration's pixel hood for the
    /// Summit Hood, which has no inventory art yet; otherwise the
    /// inventory's art.
    @ViewBuilder
    private func rewardArt(_ item: DiaryRewardItemPayload) -> some View {
        if let grade = RandomEventLampGrade.allCases.first(where: { $0.itemID.rawValue == item.itemID }) {
            Image(RandomEventArtwork().lamp(for: grade)).resizable().scaledToFit()
        } else if item.itemID == "summit_hood" {
            PixelSpriteView(sprite: .hood, scale: 5)
        } else {
            ItemArtwork(itemID: ItemID(rawValue: item.itemID))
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
                haptics?.play(reduceMotion ? DiaryCelebrationHaptics.claimBeats()
                                           : DiaryCelebrationHaptics.chestOpenBeats(landingsMS: landings))
            }
            phase = .opened(Date())
        case .failed:
            if onScreen { haptics?.play(DiaryCelebrationHaptics.claimBeats()) }
            phase = .failed(Date())
        }
    }
}
