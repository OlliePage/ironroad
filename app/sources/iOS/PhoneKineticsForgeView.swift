import IronroadCore
import SwiftUI
import UIKit

/// The forge at the end of a workout: each skill lands a blow, and every 4,000
/// XP makes a Kinetic. It presents an immutable receipt; time and taps never
/// write the wallet. What happens when is `ForgeEngine`'s; the picture is
/// `ForgeScene`'s; this is the words, the button and the player's finger.
struct PhoneKineticsForgeView: View {
    let awards: [WorkoutOutcomeSkillAward]
    let totalXP: Double
    let receipt: KineticsForgeReceipt
    let onContinue: () -> Void
    /// The button's words once it is over.
    let doneTitle: String
    /// Shows one moment, for a picture. The button is pressed at three seconds.
    let previewTime: Double?
    /// The scene beside the words, or above them, in a panel that has its own
    /// Close and Skip. Everything else, the engine with it, is the same forge.
    let isWide: Bool
    /// The page before has counted the XP, so the hammer starts by itself.
    let startsAtFirstBlow: Bool
    let isMatch: Bool
    let close: () -> Void
    let skip: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppSoundPreferenceStore.enabledKey) private var soundsEnabled = false
    @StateObject var forge: ForgeEngine
    @State private var feedback = ForgeFeedback()
    @State private var art: ForgeArt?
    @State private var visible = false
    @State private var showsMatchReceipt = false
    @GestureState private var isPressing = false

    init(awards: [WorkoutOutcomeSkillAward], totalXP: Double, receipt: KineticsForgeReceipt, onContinue: @escaping () -> Void,
         doneTitle: String = "View rewards", previewTime: Double? = nil, isWide: Bool = false,
         startsAtFirstBlow: Bool = false, isMatch: Bool = false,
         close: @escaping () -> Void = {}, skip: @escaping () -> Void = {}) {
        self.awards = awards
        self.totalXP = totalXP
        self.receipt = receipt
        self.onContinue = onContinue
        self.doneTitle = doneTitle
        self.previewTime = previewTime
        self.isWide = isWide
        self.startsAtFirstBlow = startsAtFirstBlow
        self.isMatch = isMatch
        self.close = close
        self.skip = skip
        _forge = StateObject(wrappedValue: ForgeEngine(blows: ForgeBlow.blows(xp: awards.map(\.xpAwarded), receipt: receipt),
                                                       receipt: receipt, startsAtFirstBlow: startsAtFirstBlow))
        _art = State(initialValue: previewTime == nil ? nil : ForgeArt.shared)
    }

    static let title = "The Kinetic Forge", forgedCaption = "Kinetics forged"
    static let nothingForged = "Effort carried forward"
    var toNextKinetic: String {
        "\(XPFormat.whole(Kinetics.xpPerCoin - receipt.walletAfter.wholeXP)) XP to your next Kinetic"
    }

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation(paused: !isRunning)) { timeline in
                moment(at: timeline.date, size: geometry.size)
            }
        }
        .background(isWide ? .clear : IronroadStyle.background)
        .background {
            if showsMatchReceipt {
                // Carry the wall behind the title and clock without moving the anvil.
                GeometryReader { proxy in
                    Image("KineticsForge").resizable().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                        .clipped()
                }
                .ignoresSafeArea(edges: .top)
            }
        }
        .toolbar {
            if isMatch && !isWide && !showsMatchReceipt {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Skip", action: skip).accessibilityIdentifier("phone.forge.skip")
                }
            }
            ToolbarItem(placement: .principal) {
                Text(showsMatchReceipt ? "The forge" : Self.title)
                    .font(IronroadStyle.gameFont(size: showsMatchReceipt ? 26 : 20))
                    .foregroundStyle(showsMatchReceipt ? IronroadStyle.cream : IronroadStyle.muted)
            }
        }
        .task {
            guard art == nil else { return }
            art = await Task.detached(priority: .userInitiated) { ForgeArt.shared }.value
        }
        .onAppear { visible = true }
        .onDisappear {
            // Skip closes the forge, and one tap answers it.
            let wasForging = forge.phase == .forging && isRunning
            visible = false
            forge.pause()
            feedback.shutdown()
            if wasForging { Vibration.tap(.medium, intensity: 0.6) }
        }
        .onChange(of: isRunning) { _, runs in
            if runs {
                forge.senses = feedback
                feedback.start(sounds: soundsEnabled)
                if startsAtFirstBlow { forge.begin() }
            } else {
                forge.pause()
            }
        }
        .onChange(of: isPressing) { _, presses in
            if presses { forge.press() } else { forge.release() }
        }
        .containerIdentifier("phone.forge.screen")
    }

    /// The forge waits for its pictures, and stands still while the app is away.
    private var isRunning: Bool { visible && scenePhase == .active && previewTime == nil && art != nil }

    private func moment(at date: Date, size: CGSize) -> some View {
        // Stepped as it is drawn, so the words, the metal and the blow in the
        // hand all belong to the same instant.
        let layout = isWide ? nil : PhoneForgeLayout(size: size)
        if let layout { forge.places = layout.places }
        if let previewTime { forge.show(at: previewTime) } else if isRunning { forge.advance(to: date) }
        return Group {
            if let layout {
                if isMatch, forge.phase == .done, UIDevice.current.userInterfaceIdiom == .phone {
                    MatchForgeReceipt(size: size, totalXP: totalXP, receipt: receipt, title: actionTitle, advance: advance)
                        .onAppear { showsMatchReceipt = true }
                } else {
                    phone(layout, moment: forge.realTime)
                }
            } else {
                padComposition(window: size)
            }
        }
    }

    func advance() {
        switch forge.phase {
        case .counting, .ready: forge.begin()
        case .forging: break
        case .done: onContinue()
        }
    }

    var actionTitle: String {
        switch forge.phase {
        case .counting, .ready: "Cash in your effort"
        case .forging: "Forging…"
        case .done: doneTitle
        }
    }

    // MARK: The iPhone

    private func phone(_ layout: PhoneForgeLayout, moment: Double) -> some View {
        ZStack(alignment: .top) {
            scene(moment: moment, contact: layout.contact, scale: layout.scale)
            effort(layout).opacity(forge.effortAlpha)
            row.position(x: layout.size.width / 2, y: 28).opacity(forge.rowAlpha)
            skillWords(layout.place(_:), scale: layout.scale)
            result.frame(width: layout.size.width).offset(y: 34).opacity(forge.resultAlpha)
            pouchWords(at: layout.place(forge.places.pouch), scale: layout.scale)
            VStack {
                Spacer()
                ZStack {
                    holdPrompt
                    actionButton
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 10)
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .top)
        .clipped()
        .contentShape(Rectangle())
        .simultaneousGesture(hold)
    }

    @ViewBuilder
    func scene(moment: Double, contact: CGPoint, scale: CGFloat, ground: Color = IronroadStyle.background,
               fadesIntoPage: Bool = true) -> some View {
        ZStack {
            if let art {
                ForgeScene(forge: forge, moment: moment, contact: contact, scale: scale, ground: ground,
                           fadesIntoPage: fadesIntoPage, art: art)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Anywhere on the forge will do for a finger that holds the last blow up.
    var hold: some Gesture {
        DragGesture(minimumDistance: 0).updating($isPressing) { _, presses, _ in presses = true }
    }

    private var actionButton: some View {
        // A button reacts only where its label is, so the label fills the bar.
        Button(action: advance) {
            Text(actionTitle).frame(maxWidth: .infinity, minHeight: 54).contentShape(Rectangle())
        }
        .font(IronroadStyle.gameFont(size: 24)).foregroundStyle(IronroadStyle.cream)
        .background(LinearGradient(colors: [IronroadStyle.phoneBronze, IronroadStyle.phoneBronze.opacity(0.72)],
                                   startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).stroke(IronroadStyle.phoneBevelLight, lineWidth: 1) }
        .buttonStyle(.plain)
        .modifier(ForgeActionFade(isShown: forge.phase != .forging))
        .accessibilityIdentifier("phone.forge.advance")
    }

    var holdPrompt: some View {
        Text(forge.isHeld ? "Holding. Let go to strike" : "Hold to put more into it")
            .font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.cream)
            .opacity(forge.asksToHold ? 0.9 : 0)
            .animation(.easeOut(duration: 0.15), value: forge.asksToHold)
            .allowsHitTesting(false)
    }

    private func effort(_ layout: PhoneForgeLayout) -> some View {
        let rows = (awards.count + 2) / 3, spacing = min(80, 300 / CGFloat(max(1, rows)))
        return VStack(spacing: 0) {
            IronroadStyle.wordsText("Your effort, ready to forge", size: 29).foregroundStyle(IronroadStyle.cream)
                .padding(.top, 14)
            IronroadStyle.numberText(XPFormat.whole(totalXP * forge.counted), size: 44).foregroundStyle(IronroadStyle.figure)
                .padding(.top, 8)
            Text("workout XP earned").font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.cream)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 3), spacing: 0) {
                ForEach(Array(awards.enumerated()), id: \.offset) { index, award in
                    VStack(spacing: 0) {
                        SkillIcon(skill: award.skill).frame(width: 40, height: 40)
                        Text(award.skill.displayName).font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.muted)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        IronroadStyle.numberText("+\(XPFormat.whole(award.xpAwarded * countUp(index)))", size: 18)
                            .foregroundStyle(IronroadStyle.figure).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(height: spacing)
                }
            }
            .padding(.horizontal, 22).padding(.top, 8)
        }
        .allowsHitTesting(false)
    }

    /// Each skill's figure counts up a moment after the one before it.
    func countUp(_ index: Int) -> Double { ease((forge.counted * 1.7 - Double(index) * 0.05) / 1.2) }

    /// Every skill in the order it strikes, with a green mark under those that have.
    private var row: some View {
        HStack(spacing: 0) {
            ForEach(Array(forge.blows.enumerated()), id: \.offset) { index, blow in
                let isStruck = index < forge.strikes, isNow = index == forge.current?.blow && !isStruck
                VStack(spacing: 4) {
                    skillIcon(blow).frame(width: isNow ? 34 : 28, height: isNow ? 34 : 28).frame(height: 34)
                        .opacity(isStruck || isNow ? 1 : 0.34)
                    Rectangle().fill(IronroadStyle.progress).frame(width: 20, height: 3).opacity(isStruck ? 1 : 0)
                }
                .frame(maxWidth: 40)
            }
        }
        .padding(.horizontal, 12)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func skillIcon(_ blow: ForgeBlow) -> some View {
        if let award = blow.award { SkillIcon(skill: awards[award].skill) } else { KineticCoin() }
    }

    /// The skill whose blow this is, beside the anvil. `place` turns the
    /// picture's points into the screen's.
    @ViewBuilder
    func skillWords(_ place: (CGPoint) -> CGPoint, scale: CGFloat) -> some View {
        if let current = forge.current {
            let blow = forge.blows[current.blow], isLast = current.blow == forge.blows.count - 1
            let age = forge.time - current.began, struck = current.struck.map { forge.time - $0 }
            let at = place(isLast ? forge.places.lastSkillSpot : forge.places.skillSpot)
            let size = struck.map { 1 + 0.22 * max(0, 1 - $0 * 5) } ?? mix(0.7, 1, overshoot(age / 0.2))
            VStack(spacing: isLast ? 5 : 3) {
                skillIcon(blow).frame(width: isLast ? 80 : 68, height: isLast ? 80 : 68)
                Text(blow.award.map { awards[$0].skill.displayName } ?? "Effort")
                    .font(IronroadStyle.gameFont(size: isLast ? 28 : 24)).foregroundStyle(IronroadStyle.cream)
                IronroadStyle.numberText("+\(XPFormat.whole(blow.xp)) XP", size: isLast ? 34 : 26)
                    .foregroundStyle(IronroadStyle.figure)
            }
            .fixedSize()
            .shadow(color: .black, radius: 0, x: 1, y: 1)
            .scaleEffect(size * scale)
            .position(x: at.x, y: at.y + 22 * scale)
            .opacity(min(1, age / 0.1) * forge.skillAlpha)
            .allowsHitTesting(false)
        }
    }

    private func overshoot(_ value: Double) -> Double {
        let p = min(1, max(0, value)) - 1
        return 1 + 2.9 * p * p * p + 1.9 * p * p
    }

    @ViewBuilder
    var result: some View {
        VStack(spacing: 2) {
            if receipt.forged > 0 {
                IronroadStyle.numberText("+\(CountFormat.whole(forge.shownForged))", size: 72).foregroundStyle(IronroadStyle.figure)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .scaleEffect(1 + 0.13 * forge.resultPulse)
                Text(Self.forgedCaption).font(IronroadStyle.gameFont(size: 26)).foregroundStyle(IronroadStyle.cream)
            } else {
                Text(Self.nothingForged).font(IronroadStyle.gameFont(size: 34)).foregroundStyle(IronroadStyle.cream)
                    .padding(.top, 14)
                IronroadStyle.numberText(toNextKinetic, size: 24).foregroundStyle(IronroadStyle.figure)
            }
        }
        .allowsHitTesting(false)
    }

    func pouchWords(at place: CGPoint, scale: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Your pouch").font(IronroadStyle.gameFont(size: 21)).foregroundStyle(IronroadStyle.cream)
            IronroadStyle.numberText(CountFormat.whole(forge.pouch.count), size: 46 + 5 * forge.pouch.pulse)
                .foregroundStyle(IronroadStyle.figure).frame(height: 42)
            IronroadStyle.numberText("\(XPFormat.whole(Kinetics.wholeXP(carried: forge.gauge.xp))) / 4,000 XP to the next", size: 16)
                .foregroundStyle(IronroadStyle.muted)
        }
        .fixedSize()
        .shadow(color: .black, radius: 0, x: 1, y: 1)
        .containerIdentifier("kinetics.wallet")
        .frame(width: 210, alignment: .leading)
        .scaleEffect(scale)
        .position(x: place.x + (82 + 105) * scale, y: place.y + 17 * scale)
        .opacity(forge.pouch.alpha)
        .allowsHitTesting(false)
    }
}

/// The hammer has stopped. Keep this workout's personal earnings on the
/// anvil until Continue opens the separate match with Rook.
private struct MatchForgeReceipt: View {
    let size: CGSize
    let totalXP: Double
    let receipt: KineticsForgeReceipt
    let title: String
    let advance: () -> Void

    private var scale: CGFloat { min(size.width / 402, size.height / 720) }
    private var centre: CGFloat { size.width / 2 }
    private var anvil: CGFloat { size.height * 0.51 }
    private var wallet: KineticsWallet { receipt.walletAfter }

    var body: some View {
        ZStack {
            // In the 494 × 741 painting the face of the anvil is at y = 484.
            // Keep it under the coins on short phones as well as tall ones.
            let artScale = max(scale, size.width / 494)
            Image("KineticsForge").resizable()
                .frame(width: 494 * artScale, height: 741 * artScale)
                .position(x: centre, y: anvil - 113.5 * artScale)
            LinearGradient(colors: [.clear, IronroadStyle.background], startPoint: .top, endPoint: .bottom)
                .frame(height: 133 * artScale)
                .position(x: centre, y: anvil + 192 * artScale)
            IronroadStyle.numberText("\(XPFormat.whole(totalXP)) XP", size: 42 * scale)
                .foregroundStyle(IronroadStyle.figure)
                .frame(width: max(0, size.width - 36))
                .position(x: centre, y: size.height * 0.052)
            IronroadStyle.numberText(caption, size: 36 * scale)
                .foregroundStyle(IronroadStyle.cream)
                .frame(width: max(0, size.width - 32))
                .position(x: centre, y: size.height * 0.16)
            coins.position(x: centre, y: size.height * 0.267)
            progress.position(x: centre, y: size.height * 0.398)
            if receipt.forged >= 3 {
                Image("KineticsThreeCoins").resizable().scaledToFit()
                    .frame(width: 140 * scale, height: 140 * scale)
                    .position(x: centre, y: anvil)
            } else if receipt.forged > 0 {
                HStack(spacing: -17 * scale) {
                    KineticCoin().frame(width: 58 * scale)
                    if receipt.forged == 2 { KineticCoin().frame(width: 58 * scale) }
                }
                .frame(height: 58 * scale)
                .fixedSize(horizontal: true, vertical: false)
                .position(x: centre, y: anvil)
            }
            balance.position(x: centre, y: size.height * 0.805)
            Button(title, action: advance)
                .buttonStyle(TrainStartButtonStyle(height: max(50, 60 * scale), text: max(22, 26 * scale)))
                .accessibilityIdentifier("phone.forge.advance")
                .padding(.horizontal, 16)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 12)
        }
        .lineLimit(1).minimumScaleFactor(0.65)
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    private var caption: String {
        guard receipt.forged > 0 else { return PhoneKineticsForgeView.nothingForged }
        return "\(RunCopy.kinetics(receipt.forged)) forged"
    }

    @ViewBuilder
    private var coins: some View {
        if receipt.forged == 0 {
            let left = Kinetics.xpPerCoin - wallet.wholeXP
            IronroadStyle.numberText("\(XPFormat.whole(left)) XP to your next Kinetic", size: 24 * scale)
                .foregroundStyle(IronroadStyle.figure)
        } else {
            // Keep even an exceptionally large award to a single row.
            let count = Int(min(4, receipt.forged))
            let side = (receipt.forged > 4 ? 48 : 72) * scale
            HStack(spacing: 9 * scale) {
                ForEach(0..<count, id: \.self) { _ in
                    KineticCoin().frame(width: side, height: side)
                }
                if receipt.forged > 4 {
                    IronroadStyle.numberText("+\(CountFormat.whole(receipt.forged - 4))", size: 28 * scale)
                        .foregroundStyle(IronroadStyle.figure)
                }
            }
            .frame(maxWidth: max(0, size.width - 32))
        }
    }

    private var progress: some View {
        VStack(spacing: 9 * scale) {
            IronroadStyle.numberText(KineticsWalletView.progress(wallet), size: max(16, 20 * scale))
                .foregroundStyle(IronroadStyle.cream)
            Capsule().fill(Color(hex: 0x473118))
                .overlay(alignment: .leading) {
                    Capsule().fill(IronroadStyle.figure).frame(width: 230 * scale * wallet.progress)
                }
                .frame(width: 230 * scale, height: 9 * scale)
        }
    }

    private var balance: some View {
        // Both fields on the forge receipt are whole coins, before any wager.
        let before = receipt.balanceAfter - receipt.forged
        return HStack(spacing: 10 * scale) {
            KineticCoin().frame(width: 35 * scale, height: 35 * scale)
            Text("Your balance").font(IronroadStyle.gameFont(size: max(17, 22 * scale)))
                .foregroundStyle(IronroadStyle.cream)
            Spacer(minLength: 0)
            HStack(spacing: 6 * scale) {
                IronroadStyle.numberText(CountFormat.whole(before), size: 24 * scale)
                Image(systemName: "arrow.right").font(.system(size: 16 * scale, weight: .semibold))
                IronroadStyle.numberText(CountFormat.whole(receipt.balanceAfter), size: 24 * scale)
            }
            .foregroundStyle(IronroadStyle.figure)
        }
        .padding(.horizontal, 14 * scale)
        .frame(width: size.width - 74 * scale, height: 68 * scale)
        .background {
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(hex: 0x211A0F).opacity(0.95)).strokeBorder(TrainPalette.quietEdge)
        }
        .containerIdentifier("kinetics.wallet")
    }
}

/// The approved picture on this iPhone: the words hang from the top, the pouch
/// and the button stand on the bottom, and the anvil keeps its place above them.
struct PhoneForgeLayout {
    let size: CGSize
    var scale: CGFloat { size.width / 402 }
    var contact: CGPoint { CGPoint(x: size.width / 2, y: size.height - 270 * scale) }
    var places: ForgePlaces {
        ForgePlaces(skillSpot: CGPoint(x: -95, y: 132 - contact.y / scale), lastSkillSpot: CGPoint(x: -79, y: 136 - contact.y / scale))
    }
    func place(_ point: CGPoint) -> CGPoint { CGPoint(x: contact.x + point.x * scale, y: contact.y + point.y * scale) }
}

/// The button goes while the hammer works. It stays on the screen, too faint to
/// see, so that a screen test can wait for its next words.
struct ForgeActionFade: ViewModifier {
    let isShown: Bool
    func body(content: Content) -> some View {
        content.opacity(isShown ? 1 : 0.011).allowsHitTesting(isShown)
            .animation(.easeOut(duration: 0.2), value: isShown)
    }
}

#if DEBUG
/// Explicit isolated Simulator art proof; not reachable from the shipping app.
struct PhoneForgeProof: View {
    private var carryProof: Bool { ProcessInfo.processInfo.arguments.contains("--ironroad-forge-carry-proof") }
    private var receipt: KineticsForgeReceipt {
        try! Kinetics.forge(xp: carryProof ? 600 : 46_208.02, bankedUnits: carryProof ? 76_100_000 : 78_875_000)
    }
    @State private var showReceipt = false
    private var proofTime: Double? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--ironroad-forge-time"), args.indices.contains(i + 1) else { return nil }
        return Double(args[i + 1])
    }
    var body: some View {
        NavigationStack {
            if showReceipt { KineticsRewardView(receipt: receipt) }
            else {
                proof(time: proofTime)
            }
        }.preferredColorScheme(.dark)
            .toolbarBackground(IronroadStyle.phoneRail, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }

    private var proofAwards: [WorkoutOutcomeSkillAward] {
        let skills: [Skill] = [.chest, .back, .shoulders, .biceps, .triceps, .forearms, .quads, .hamstrings, .glutes]
        let values = [3965.11, 22856.5, 3884.28, 1214.24, 1832.19, 1214.24, 1946.66, 2059.88, 7235.53]
        let total = carryProof ? 600.0 : 46_208.02
        return zip(skills, values).map { skill, value in
            let earned = value * total / values.reduce(0, +)
            return WorkoutOutcomeSkillAward(skill: skill, xpAwarded: earned, totalXPBefore: 0,
                totalXPAfter: earned, levelBefore: 1, levelAfter: LevelCurve.level(forXP: Int(earned)))
        }
    }

    private func proof(time: Double?) -> some View {
        PhoneKineticsForgeView(awards: proofAwards, totalXP: carryProof ? 600 : 46_208.02, receipt: receipt, onContinue: { showReceipt = true }, previewTime: time)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) {
                    Button("Skip") { showReceipt = true }.accessibilityIdentifier("phone.forge.skip")
                } }
    }
}
#endif
