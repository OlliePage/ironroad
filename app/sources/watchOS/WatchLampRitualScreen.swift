import IronroadCore
import SwiftUI
import UIKit
import WatchKit

/// The Watch lamp ritual: choose a skill with the Digital Crown, hold to rub
/// one lamp, then the ring reward; or the not-sent, refused and pending states. Laid out on the approved frames' 205 × 251 pt canvas
/// (`design/concepts/items/2026-10-03-lamp-ritual/source/render.cjs`) and
/// scaled to the watch, so every case keeps the drawn composition.
struct WatchLampRitualScreen: View {
    let grade: LampGrade
    @ObservedObject var skills: SkillGridViewModel
    @ObservedObject var bag: WatchBagReadModel
    @ObservedObject var store: WatchLampRitualStore
    let refresh: () async -> Void
    @State private var crown = 0.0
    /// The skill on the card. The crown's place alone would not do: new XP
    /// moves the skills, and the place would then belong to another one.
    @State private var chosen: Skill?
    @State private var gate = LampHoldGate()
    @State private var holding = false
    @State private var looks = 0
    @State private var heldSkill: Skill?
    @State private var levelsNeededSince = Date()
    @State private var ring = 0.0
    /// The reward's lamp starts exactly where the chooser's was and eases up to its smaller size.
    @State private var lampSettled = false
    @Environment(\.scenePhase) private var scenePhase

    private var totals: [Skill: Double] {
        Dictionary(uniqueKeysWithValues: skills.snapshots.map { ($0.skill, $0.totalXP) })
    }
    private func best(_ skill: Skill) -> Int? { skills.snapshots.first { $0.skill == skill }?.best }
    private var levelsLive: Bool {
        LampSpendPresentation.levelsAreLive(lastReadStartedAt: skills.lastSuccessfulReadStartedAt,
                                            neededSince: max(levelsNeededSince, store.settledAt ?? .distantPast))
    }
    /// True only once a bag read asked for after the last rub settled has come in, whoever asked.
    private var stockFresh: Bool {
        (bag.lastSuccessfulReadStartedAt ?? .distantPast) >= (store.settledAt ?? .distantPast)
    }
    private func options(_ grade: LampGrade) -> [LampSpendPresentation.SkillOption] {
        guard levelsLive else { return [] }
        return LampSpendPresentation.options(grade: grade, quantity: 1, totalXPBySkill: totals)
    }
    private var ordered: [LampSpendPresentation.SkillOption] { LampRitualOrdering.watch(options(grade)) }
    private var held: Int? { bag.quantity(for: grade.itemID) }
    /// The crown is frozen while holding: the skill under the finger is the one rubbed.
    private var index: Int {
        LampRitualOrdering.place(of: heldSkill ?? store.rubOnShow?.skill ?? chosen, in: ordered)
    }
    /// The lamp being rubbed, which is another one when this page was opened meanwhile.
    private var shownGrade: LampGrade { store.rubOnShow?.grade ?? grade }
    /// Nil until the levels have been read.
    private var onCard: LampSpendPresentation.SkillOption? {
        if let rub = store.rubOnShow { return options(rub.grade).first { $0.skill == rub.skill } }
        return ordered.isEmpty ? nil : ordered[index]
    }
    private var crownActive: Bool { !holding && store.status == .idle && ordered.count > 1 }
    private var title: String {
        "\(LampSpendPresentation.lampName(shownGrade)) ×\(bag.quantity(for: shownGrade.itemID).map(String.init) ?? "–")"
    }
    private var isRewarding: Bool { if case .confirmed = store.status { return true }; return false }
    /// Leads back to this page's own lamp, so it names that one when another was rubbed.
    private var tryAgainText: String { shownGrade == grade ? LampRitualCopy.tryAgain : LampRitualCopy.watchUse(grade) }
    private var lampAsset: String? {
        WatchBagArt.entry(forUnownedBagID: BagInventoryProjection.Row.id(for: shownGrade.itemID))?.assetName
    }

    var body: some View {
        LampCanvas {
            switch store.status {
            case .sending where store.isChecking: checking
            case .idle, .sending: chooser
            case .confirmed(let response): reward(response)
            case .notSent(let reason):
                message(WatchActionCopy.message(for: reason, isRetry: false), detail: LampRitualCopy.watchUnspent,
                        phone: reason.isSettledOnTheIPhone, button: tryAgainText, id: "watch.lamp.not-sent", action: tryAgain)
            case .pending:
                message(store.checkStopped == nil ? LampRitualCopy.unconfirmed : LampRitualCopy.watchUnconfirmed,
                        detail: store.checkStopped.map { WatchActionCopy.message(for: $0, isRetry: true) },
                        phone: store.checkStopped?.isSettledOnTheIPhone ?? false, button: LampRitualCopy.checkResult,
                        id: "watch.lamp.check-result") {
                    Task {
                        await store.checkResult()
                        if case .confirmed(let response) = store.status {
                            SystemWatchHaptics().play(WatchOutcomeFeedback.haptic(for: response, isCheck: true))
                        }
                        await readAgain()
                    }
                }
            case .refused:
                message(LampSpendPresentation.failureNotApplied, detail: nil, phone: false, button: tryAgainText,
                        id: "watch.lamp.try-again", action: tryAgain)
            }
        }
        // The chooser and the reward cross-fade; the lamp itself is drawn identically in both, so
        // nothing visibly jumps.
        .animation(.easeInOut(duration: 0.4), value: isRewarding)
        .focusable(crownActive)
        .digitalCrownRotation($crown, from: 0, through: Double(max(1, ordered.count - 1)), by: 1,
                              sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
        .onChange(of: crown) { _, place in
            guard !ordered.isEmpty else { return }
            chosen = ordered[min(max(0, Int(place.rounded())), ordered.count - 1)].skill
        }
        .onChange(of: ordered.map(\.skill), initial: true) { _, order in
            guard let first = order.first else { return }
            chosen = chosen ?? first
            crown = Double(LampRitualOrdering.place(of: chosen, in: ordered))
        }
        .navigationTitle("")
        .containerIdentifier("watch.lamp")
        .task {
            store.pageOpened()
            await skills.refresh()
        }
        .task(id: LampLook(status: store.status, isOnScreen: scenePhase == .active)) {
            // An outcome that comes as the page is being left, or with the wrist
            // down, has not been read. So it has to stay in view for a moment.
            guard scenePhase == .active, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            store.outcomeWasRead()
        }
        // Also for a reward that was there before the page was.
        .onChange(of: store.status, initial: true) { _, status in
            if status != .sending { endHold() }
            if case .confirmed = status {
                ring = 0
                withAnimation(.easeOut(duration: 0.9).delay(0.15)) { ring = 1 }
                withAnimation(.easeInOut(duration: 0.4)) { lampSettled = true }
            } else {
                lampSettled = false
            }
        }
    }

    // MARK: W1 choose / W2 hold

    @ViewBuilder private var chooser: some View {
        LampTitle(text: title)
        LampGlow(color: Color(hex: 0xD49E38), radius: 68, strength: holding || store.status == .sending ? 0.55 : 0.28)
            .position(x: 102, y: 83)
        lampImage
            .rotationEffect(.radians(holding || store.status == .sending ? -0.1 : 0))
            .position(x: 103.4, y: 77.6)
            .transition(.identity)
            .animation(.easeOut(duration: 0.2), value: holding)
        if let onCard {
            card(onCard)
            dots
            holdButton(onCard)
        } else {
            levelsState
        }
    }

    @ViewBuilder private var lampImage: some View { lampPicture(size: 109.5) }

    @ViewBuilder private func lampPicture(size: CGFloat) -> some View {
        if let lampAsset {
            Image(ironroad: lampAsset).resizable().scaledToFit().frame(width: size, height: size)
        }
    }

    @ViewBuilder private var levelsState: some View {
        let failed = !skills.isLoading && skills.errorMessage != nil
        LampPanel(selected: false, radius: 8).frame(width: 175, height: 65).position(x: 102.5, y: 152.5)
        if failed {
            Text(LampSpendPresentation.levelsUnavailable)
                .font(.system(size: 10.5, weight: .medium)).foregroundStyle(LampStyle.muted)
                .multilineTextAlignment(.center).minimumScaleFactor(0.6)
                .frame(width: 160, height: 56).position(x: 102.5, y: 152.5)
            LampButton(text: LampSpendPresentation.retryLevels, width: 165, height: 33)
                .position(x: 102.5, y: 224.5)
                .onTapGesture {
                    levelsNeededSince = Date()
                    Task { await refresh(); await skills.refresh() }
                }
        } else {
            VStack(spacing: 6) {
                ProgressView().tint(LampStyle.cream)
                Text(LampSpendPresentation.levelsLoading).font(.system(size: 11, weight: .medium))
                    .foregroundStyle(LampStyle.muted)
            }
            .frame(width: 165).position(x: 102.5, y: 152.5)
        }
    }

    private func card(_ option: LampSpendPresentation.SkillOption) -> some View {
        ZStack(alignment: .topLeading) {
            LampPanel(selected: true, radius: 8).frame(width: 175, height: 65)
            SkillIcon(skill: option.skill).frame(width: 39, height: 39).position(x: 30, y: 29)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(option.skill.displayName) \(option.level.map(String.init) ?? "–")")
                    .font(IronroadStyle.gameFont(size: 17)).foregroundStyle(LampStyle.cream)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .frame(width: 106, height: 19, alignment: .leading)
                Text(option.preview.map { LampRitualCopy.watchCardDetail($0, best: best(option.skill)) } ?? option.detail)
                    .font(.system(size: 11.3, weight: .heavy))
                    .foregroundStyle(option.isAvailable ? IronroadStyle.figure : LampStyle.muted)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .frame(width: 106, height: 19, alignment: .leading)
            }
            .offset(x: 62, y: 6.5)
            LampBar(bar: LampRitualBar.preview(totalXP: totals[option.skill] ?? 0, outcome: option.preview))
                .frame(width: 151, height: 5).offset(x: 11, y: 53)
        }
        .frame(width: 175, height: 65)
        .position(x: 102.5, y: 152.5)
        .accessibilityIdentifier("watch.lamp.card")
    }

    private var dots: some View {
        let count = min(7, ordered.count)
        let lit = ordered.count <= 7 ? index : Int((Double(index) / Double(ordered.count - 1) * 6).rounded())
        return HStack(spacing: 5) {
            ForEach(0..<count, id: \.self) { dot in
                Circle().fill(dot == lit ? IronroadStyle.figure : Color(hex: 0x6B634B)).frame(width: 3, height: 3)
            }
        }
        .position(x: 103.5, y: 195.5)
    }

    private func holdButton(_ option: LampSpendPresentation.SkillOption) -> some View {
        let sending = store.status == .sending
        #if DEBUG
        LampHoldGate.drawSlowlyForReview(whileHeld: holding)
        #endif
        let size = CGSize(width: 165, height: 33), slack: CGFloat = 20
        return LampButton(text: holding || sending ? LampRitualCopy.rubbing : LampRitualCopy.holdToRub,
                          width: size.width, height: size.height,
                          progress: sending ? 1 : gate.progress(at: ProcessInfo.processInfo.systemUptime))
        .onChange(of: looks) { _, _ in
            if gate.shouldSubmit(at: ProcessInfo.processInfo.systemUptime) { submit(option) }
        }
        .task(id: holding) { if holding { await LampHoldGate.keepLooking { looks += 1 } } }
        .opacity(option.isAvailable ? 1 : 0.45)
        .onLongPressGesture(minimumDuration: LampHoldGate.gestureDuration, maximumDistance: .infinity) {
            // Nothing to do here: the gate says when the hold is full.
        } onPressingChanged: { pressing in
            guard option.isAvailable, store.status != .sending else { return }
            holding = pressing
            if pressing {
                heldSkill = option.skill
                gate.begin(at: ProcessInfo.processInfo.systemUptime)
                WKInterfaceDevice.current().play(.start)
            } else if gate.shouldSubmit(at: ProcessInfo.processInfo.systemUptime) {
                // A full hold released before a look saw it cross the line.
                submit(option)
            } else {
                endHold()
            }
        }
        // The long press goes on reporting a finger that has slid off.
        .simultaneousGesture(DragGesture(minimumDistance: slack).onChanged { drag in
            if LampHoldGate.hasLeft(size, finger: drag.location, slack: slack) { endHold() }
        })
        .disabled(!option.isAvailable || sending)
        .onDisappear { endHold() }
        .position(x: 102.5, y: 224.5)
        .accessibilityIdentifier("watch.lamp.hold")
    }

    /// A press that ended without a rub, a finger that slid off or a screen that
    /// moved on: nothing may be left armed for `shouldSubmit` to fire later
    /// without a finger down.
    private func endHold() {
        holding = false
        gate.cancel()
        if !gate.hasSubmitted { heldSkill = nil }
    }

    private func submit(_ pressed: LampSpendPresentation.SkillOption) {
        // Rub the skill that was under the finger, re-read from the current
        // options so a skill that can no longer take the lamp is never sent.
        let skill = heldSkill ?? pressed.skill
        holding = false
        guard let option = ordered.first(where: { $0.skill == skill }), option.isAvailable,
              store.status != .sending else { gate.reset(); heldSkill = nil; return }
        Task {
            await store.rub(grade: grade, skill: option.skill)
            gate.reset()
            heldSkill = nil
            switch store.status {
            case .confirmed(let response):
                SystemWatchHaptics().play(WatchOutcomeFeedback.haptic(for: response, isCheck: false))
            case .notSent, .refused, .pending: WKInterfaceDevice.current().play(.failure)
            default: break
            }
            await readAgain()
        }
    }

    /// After a rub has settled, whichever way: the levels and the stock on show are from before it.
    private func readAgain() async {
        // Read the stock directly rather than through the hub's cycle, which can
        // hand back a pass that started before the spend settled.
        async let stock: Void = bag.refresh()
        async let levels: Void = skills.refresh()
        _ = await (stock, levels)
    }

    /// Check result in flight: the waiting rub's own skill, never the chooser's
    /// current one, so the screen never suggests a different skill is being rubbed.
    @ViewBuilder private var checking: some View {
        LampTitle(text: title)
        LampGlow(color: Color(hex: 0xD49E38), radius: 68, strength: 0.55).position(x: 102, y: 83)
        lampImage.position(x: 103.4, y: 77.6)
        if let skill = store.outstanding?.skill {
            ZStack(alignment: .topLeading) {
                LampPanel(selected: true, radius: 8).frame(width: 175, height: 65)
                SkillIcon(skill: skill).frame(width: 39, height: 39).position(x: 30, y: 32.5)
                VStack(alignment: .leading, spacing: 0) {
                    Text(skill.displayName)
                        .font(IronroadStyle.gameFont(size: 17)).foregroundStyle(LampStyle.cream)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .frame(width: 106, height: 19, alignment: .leading)
                    Text(LampRitualCopy.checking)
                        .font(.system(size: 11.3, weight: .heavy)).foregroundStyle(LampStyle.muted)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .frame(width: 106, height: 19, alignment: .leading)
                }
                .offset(x: 62, y: 13)
            }
            .frame(width: 175, height: 65)
            .position(x: 102.5, y: 152.5)
            .accessibilityIdentifier("watch.lamp.checking")
        }
        ProgressView().tint(LampStyle.cream).position(x: 102.5, y: 224.5)
    }

    // MARK: W3 reward

    @ViewBuilder private func reward(_ response: LampSpendResponse) -> some View {
        if let light = UIImage(named: "LampRitualRewardLight") {
            Image(uiImage: light).resizable().frame(width: 245, height: 388).opacity(0.84).position(x: 102.5, y: 140)
        }
        LampGlow(color: Color(hex: 0xFFDDA0), radius: 192, strength: 0.67).position(x: 102.5, y: 112)
        LampGlow(color: Color(hex: 0xFFF6D6), radius: 80, strength: 0.6).position(x: 102.5, y: 64)
        // The lamp stays at the top of the reward; the skill's ring sits left of the gain.
        lampPicture(size: lampSettled ? 96 : 109.5)
            .position(x: 103.4, y: lampSettled ? 66 : 77.6)
            .transition(.identity)
        ZStack {
            Circle().trim(from: 0, to: min(ring, 0.98))
                .stroke(Color(hex: 0x6F853E), style: StrokeStyle(lineWidth: 4))
            Circle().trim(from: 0.98, to: max(0.98, ring))
                .stroke(Color(hex: 0xFFE487), style: StrokeStyle(lineWidth: 4))
                .shadow(color: IronroadStyle.figure, radius: 3)
        }
        .rotationEffect(.degrees(-90))
        .frame(width: 46, height: 46)
        .position(x: 44, y: 141)
        Circle().fill(Color(hex: 0x191A12)).frame(width: 38.2, height: 38.2).position(x: 44, y: 141)
        SkillIcon(skill: response.skill).frame(width: 30, height: 30).position(x: 44, y: 140.7)
        IronroadStyle.numberText(LampRitualCopy.gain(response.xp), size: 28).foregroundStyle(Color(hex: 0xFFF4CE))
            .lineLimit(1).minimumScaleFactor(0.5).frame(width: 124).position(x: 138, y: 141)
            .accessibilityIdentifier("watch.lamp.reward")
        Text(LampRitualCopy.watchReached(skill: response.skill, xp: response.xp, levelBefore: response.levelBefore,
                                         levelAfter: response.levelAfter, best: response.bestLevelBefore))
            .font(.system(size: 12.5, weight: .heavy)).foregroundStyle(LampStyle.cream)
            .lineLimit(1).minimumScaleFactor(0.6).frame(width: 190).position(x: 102.5, y: 176)
        if response.duplicate {
            Text(LampRitualCopy.earlierRubConfirmed).font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(LampStyle.muted).lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: 190).position(x: 102.5, y: 193)
        }
        if LampRitualFlow.offersRubAnother(left: held, stockFresh: stockFresh, levelsLive: levelsLive) {
            LampButton(text: shownGrade == grade ? LampRitualCopy.watchRubAnother : LampRitualCopy.watchUse(grade),
                       width: 165, height: 33)
                .onTapGesture {
                    chosen = ordered.first?.skill
                    crown = 0
                    store.acknowledge()
                }
                .position(x: 102.5, y: 224.5)
                .accessibilityIdentifier("watch.lamp.rub-another")
        }
    }

    // MARK: W4 the not-sent, refused and pending states

    /// Back to the choice. A page opened during the rub has turned to no skill of
    /// its own, so it goes on with the one the player rubbed.
    private func tryAgain() {
        if let rub = store.rubOnShow, rub.grade == grade {
            chosen = rub.skill
            crown = Double(LampRitualOrdering.place(of: chosen, in: ordered))
        }
        store.acknowledgeFailure()
    }

    @ViewBuilder private func message(_ text: String, detail: String?, phone: Bool, button: String, id: String,
                                      action: @escaping () -> Void) -> some View {
        LampTitle(text: title)
        if phone {
            LampPhoneGlyph().position(x: 102.5, y: 85)
        } else {
            lampImage.scaleEffect(0.6).position(x: 103.4, y: 82)
        }
        let long = text.count > 40
        // Between the picture and the button. The longer of the two gets the room.
        VStack(spacing: 5) {
            Text(text)
                .font(.system(size: long ? 13 : 16, weight: .bold)).foregroundStyle(LampStyle.cream)
                .lineSpacing(long ? 1 : 0.5)
                .multilineTextAlignment(.center).minimumScaleFactor(0.7)
            if let detail {
                Text(detail)
                    .font(.system(size: 11.5, weight: .heavy)).foregroundStyle(LampStyle.muted)
                    .lineSpacing(1)
                    .multilineTextAlignment(.center).minimumScaleFactor(0.7)
            }
        }
        .frame(width: 174, height: 94)
        .position(x: 102.5, y: 165)
        LampButton(text: button, width: 165, height: 30)
            .onTapGesture(perform: action)
            .position(x: 102.5, y: 231)
            .accessibilityIdentifier(id)
    }
}

/// What the player has in front of them, and whether they can be looking at it.
private struct LampLook: Equatable {
    let status: WatchLampRitualStore.Status
    let isOnScreen: Bool
}

// MARK: - Drawing, after the render's helpers

private enum LampStyle {
    static let cream = Color(hex: 0xF2E6C9)
    static let muted = Color(hex: 0xA89E7E)
}

/// Lays the content out on the approved 205 × 251 pt canvas over the darkened
/// stone, then scales the whole canvas to the watch's screen.
private struct LampCanvas<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / 205, proxy.size.height / 251)
            ZStack(alignment: .topLeading) {
                Color(hex: 0x141109)
                if let stone = UIImage(named: "LampRitualStone") {
                    Image(uiImage: stone).resizable().frame(width: 205, height: 251)
                }
                Color(hex: 0x090B08).opacity(0xBB / 255.0)
                content
            }
            .frame(width: 205, height: 251)
            .scaleEffect(scale)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .ignoresSafeArea()
        .background(Color(hex: 0x141109).ignoresSafeArea())
        .containerBackground(Color(hex: 0x141109), for: .navigation)
    }
}

private struct LampTitle: View {
    let text: String
    var body: some View {
        // The frames draw it at 17 pt across the top; the watch keeps its clock
        // and back button in that row, so the title fits the gap between them.
        Text(text).font(IronroadStyle.gameFont(size: 15)).foregroundStyle(LampStyle.cream)
            .lineLimit(1).minimumScaleFactor(0.7).frame(width: 80).position(x: 97, y: 27.5)
    }
}

/// `glow()`: a radial fall-off from the colour, through half strength at 40%, to clear.
private struct LampGlow: View {
    let color: Color
    let radius: CGFloat
    let strength: Double
    var body: some View {
        RadialGradient(stops: [.init(color: color, location: 0), .init(color: color.opacity(0x88 / 255.0), location: 0.4),
                               .init(color: color.opacity(0), location: 1)],
                       center: .center, startRadius: 0, endRadius: radius)
            .frame(width: radius * 2, height: radius * 2)
            .opacity(strength)
            .allowsHitTesting(false)
    }
}

/// `panel()`: the dark olive gradient, a bronze (or gold when selected) rim,
/// a faint inner line and the speckled stone grain.
private struct LampPanel: View {
    let selected: Bool
    let radius: CGFloat
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        ZStack {
            shape.fill(LinearGradient(colors: [Color(hex: 0x303228).opacity(0.96), Color(hex: 0x161B16).opacity(0.96)],
                                      startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.67), radius: 4, y: 3)
            shape.stroke(selected ? Color(hex: 0xE0BE61) : Color(hex: 0x777054), lineWidth: selected ? 1.6 : 1)
            RoundedRectangle(cornerRadius: radius - 1).inset(by: 1.5)
                .stroke(Color(hex: 0xBFA77C).opacity(0x24 / 255.0), lineWidth: 0.7)
            Canvas { context, size in
                let w = Int(size.width), h = Int(size.height)
                guard w > 4, h > 4 else { return }
                for i in 0..<(w * h / 170) {
                    let rect = CGRect(x: CGFloat((i * 73 + 17) % w), y: CGFloat((i * 47 + 13) % h), width: 1.3, height: 1.3)
                    context.fill(Path(rect), with: .color(i % 2 == 1 ? Color(hex: 0xFFF7D1).opacity(0.03) : .black.opacity(0.14)))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: radius).inset(by: 2))
        }
    }
}

/// `bar()`: the dark track, green progress through the level, and the gold
/// slice this lamp would add, glowing, with a bright mark where it ends.
private struct LampBar: View {
    let bar: LampRitualBar
    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width, height = proxy.size.height
            let current = max(0, min(1, bar.current))
            let gain = bar.gain > 0 ? max(min(bar.gain, 1 - current), 2 / width) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(Color(hex: 0x0B0D09))
                ZStack(alignment: .leading) {
                    Rectangle().fill(LinearGradient(colors: [Color(hex: 0x9EAE54), Color(hex: 0x50632C)],
                                                    startPoint: .top, endPoint: .bottom))
                        .frame(width: width * current)
                    if gain > 0 {
                        Rectangle()
                            .fill(LinearGradient(colors: [Color(hex: 0xC89029), Color(hex: 0xFFF3A5)],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(width: width)
                            .mask(alignment: .leading) {
                                Rectangle().frame(width: width * gain).offset(x: width * current)
                            }
                            .shadow(color: Color(hex: 0xFFE383), radius: 3.5)
                        Rectangle().fill(Color(hex: 0xFFF2A0)).frame(width: 1, height: height)
                            .offset(x: min(width - 1, width * (current + gain) - 1))
                    }
                }
                .clipShape(Capsule().inset(by: 1))
                Capsule().stroke(Color(hex: 0x6C6343).opacity(0x44 / 255.0), lineWidth: 0.7)
            }
        }
    }
}

/// `button()`, secondary style, with the hold's gold fill growing from the left.
private struct LampButton: View {
    let text: String
    let width: CGFloat
    let height: CGFloat
    var progress: Double = 0
    var body: some View {
        let shape = Capsule()
        ZStack(alignment: .leading) {
            shape.fill(LinearGradient(colors: [Color(hex: 0x373229), Color(hex: 0x221E17)], startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.53), radius: 4, y: 3)
            shape.stroke(Color(hex: 0x716044), lineWidth: 1)
            if progress > 0 {
                ZStack(alignment: .leading) {
                    Rectangle().fill(LinearGradient(colors: [Color(hex: 0xC98D29), Color(hex: 0xFFE887)],
                                                    startPoint: .leading, endPoint: .trailing))
                        .mask(alignment: .leading) { Rectangle().frame(width: width * progress) }
                    Rectangle().fill(Color(hex: 0xFFF2A0)).frame(width: 1.5)
                        .offset(x: width * progress - 1)
                }
                .clipShape(shape)
            }
            Text(text).font(IronroadStyle.gameFont(size: 21)).foregroundStyle(LampStyle.cream)
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(width: width, height: height).offset(y: 1)
        }
        .frame(width: width, height: height)
        .contentShape(shape)
    }
}

private extension WatchNotSent {
    /// What to do about it is done on the iPhone, so the page shows one.
    var isSettledOnTheIPhone: Bool {
        switch self {
        case .noKey, .keyRefused, .changesOff, .notPossible, .notAllowed: true
        case .noSignal, .unreachable: false
        }
    }
}

/// The render's own bronze phone: a rounded body, a dark screen and a home bar.
private struct LampPhoneGlyph: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 5).fill(Color(hex: 0x27291E))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(hex: 0xBFA56A), lineWidth: 2))
                .frame(width: 37, height: 60)
            RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0x15170F))
                .overlay(RoundedRectangle(cornerRadius: 1).stroke(Color(hex: 0x797055), lineWidth: 1))
                .frame(width: 25, height: 41).offset(x: 6, y: 7)
            RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0xBFA56A)).frame(width: 9, height: 2).offset(x: 14, y: 52)
        }
        .frame(width: 37, height: 60)
    }
}
