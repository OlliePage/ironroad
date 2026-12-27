import IronroadCore
import SwiftUI
import UIKit

/// Presents an immutable receipt. Time and taps never write the wallet.
struct PhoneKineticsForgeView: View {
    let awards: [WorkoutOutcomeSkillAward]
    let totalXP: Double
    let receipt: KineticsForgeReceipt
    let onContinue: () -> Void
    var previewTime: Double? = nil
    /// The scene beside the words, or above them, in a panel that has its own
    /// Close and Skip. Everything else, the clock with it, is the same forge.
    var isWide = false
    var close: () -> Void = {}
    var skip: () -> Void = {}
    @Environment(\.scenePhase) private var scenePhase
    @State private var clock = ForgeClock()
    @State private var visible = false
    @State private var settled = false
    @State private var strikesPlayed = 0
    @State private var stage = PhoneForgeStage.workout

    var displayedStage: PhoneForgeStage {
        guard let previewTime else { return stage }
        return previewTime < 3 ? .workout : previewTime < PhoneForgeStage.forging.endTime ? .forging : .banked
    }

    static let title = "The Kinetic Forge", forgedCaption = "Kinetics forged"
    static let nothingForged = (title: "Effort carried forward", line: "Nothing lost. Your next Kinetic is closer.")

    var body: some View {
        GeometryReader { geometry in
            if isWide {
                clocked { padComposition(time: $0, window: geometry.size) }
            } else {
                ScrollView {
                    clocked { time in
                        composition(time: time, width: min(480, geometry.size.width),
                                    height: max(700, geometry.size.height))
                    }
                    .frame(maxWidth: .infinity)
                }.scrollIndicators(.hidden)
            }
        }
        .background(isWide ? .clear : IronroadStyle.background)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(Self.title).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.muted)
            }
        }
        .onAppear {
            visible = true
            if scenePhase == .active && !settled { clock.resume(at: Date()) }
        }
        .onDisappear {
            clock.pause(at: Date())
            visible = false
        }
        .onChange(of: scenePhase) { _, new in
            if new == .active && visible && !settled {
                clock.resume(at: Date())
            } else {
                clock.pause(at: Date())
            }
        }
        .containerIdentifier("phone.forge.screen")
    }

    private func clocked(@ViewBuilder _ scene: @escaping (Double) -> some View) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60,
            paused: !visible || scenePhase != .active || settled || previewTime != nil)) { timeline in
            let time = previewTime ?? stage.animationTime(elapsed: clock.elapsed(at: timeline.date))
            scene(time).onChange(of: time) { _, value in observe(time: value) }
        }
    }

    func advance() {
        guard stage != .forging else { return }
        guard let next = stage.next else { onContinue(); return }
        stage = next
        clock = ForgeClock()
        clock.resume(at: Date())
        settled = false
        strikesPlayed = 0
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }

    private func observe(time: Double) {
        if stage == .workout, previewTime == nil, time >= stage.endTime, !settled {
            clock.pause(at: Date())
            settled = true
            return
        }
        guard stage == .forging, previewTime == nil, visible, scenePhase == .active else { return }
        let count = ForgeMotion(time: time, makesCoins: receipt.forged > 0).completedStrikes
        if count > strikesPlayed {
            strikesPlayed = count
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: count == 3 ? 1 : 0.75)
        }
        if time >= PhoneForgeStage.forging.endTime {
            stage = .banked
            clock.pause(at: Date())
            settled = true
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    private func composition(time: Double, width: CGFloat, height: CGFloat) -> some View {
        let motion = ForgeMotion(time: time, makesCoins: receipt.forged > 0)
        let scale = width / 402
        // Reserve the bottom rail before placing the anvil. On shorter phones
        // its contact plane still stays above the caption and wallet.
        let sceneTop = max(24, min(120, height - 315 - width * 0.975))
        let contact = CGPoint(x: width / 2, y: sceneTop + width * 0.975)
        let reveal = shown(motion)
        return ZStack(alignment: .top) {
            ZStack {
                Image("KineticsForgeDie").resizable().interpolation(.none)
                    .frame(width: width, height: width * 1.5)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0),
                        .init(color: .white, location: 0.18), .init(color: .white, location: 0.72),
                        .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                    .position(x: width / 2, y: sceneTop + width * 0.75)

                LinearGradient(stops: [.init(color: IronroadStyle.background, location: 0),
                    .init(color: IronroadStyle.background.opacity(0), location: 0.28),
                    .init(color: IronroadStyle.background.opacity(0), location: 0.70),
                    .init(color: IronroadStyle.background, location: 1)], startPoint: .top, endPoint: .bottom)
                work(motion, contact: contact, scale: scale, sourceY: 240)
            }
            .frame(width: width, height: height)
            .offset(y: motion.impact * 2)
            .allowsHitTesting(false)

            VStack(spacing: 7) {
                Text(headline)
                    .font(IronroadStyle.gameFont(size: 31)).foregroundStyle(IronroadStyle.cream)
                Text(subheadline)
                    .font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.muted)
            }.multilineTextAlignment(.center).padding(.horizontal, 18).padding(.top, 20)

            VStack(spacing: 3) {
                IronroadStyle.numberText(XPFormat.whole(totalXP * motion.countUp), size: 44).foregroundStyle(IronroadStyle.figure)
                Text("workout XP earned").font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.cream)
            }
            .opacity(1 - motion.effortFade)
            .offset(y: 108 + motion.effortFade * 25)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 9) {
                ForEach(Array(awards.enumerated()), id: \.offset) { index, award in
                    VStack(spacing: 2) {
                        Text(award.skill.displayName).font(IronroadStyle.gameFont(size: 15))
                            .foregroundStyle(IronroadStyle.muted)
                        IronroadStyle.numberText("+\(XPFormat.whole(award.xpAwarded * motion.skillCountUp(index)))", size: 18)
                            .foregroundStyle(IronroadStyle.figure)
                    }
                }
            }
            .padding(.horizontal, 30).opacity(1 - motion.effortFade)
            .offset(y: 193 + motion.effortFade * 35)

            VStack(spacing: 5) {
                if receipt.forged > 0 {
                    IronroadStyle.numberText("+\(CountFormat.whole(receipt.forged))", size: 58)
                        .foregroundStyle(IronroadStyle.figure)
                    Text(Self.forgedCaption).font(IronroadStyle.gameFont(size: 25)).foregroundStyle(IronroadStyle.cream)
                } else {
                    Text(Self.nothingForged.title).font(IronroadStyle.gameFont(size: 27)).foregroundStyle(IronroadStyle.figure)
                    Text(Self.nothingForged.line)
                        .font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.muted)
                }
            }
            .multilineTextAlignment(.center).padding(.horizontal, 16)
            .opacity(reveal).offset(y: (height < 760 ? 140 : 182) + (1 - reveal) * 10)

            VStack(spacing: 12) {
                Spacer()
                walletSummary.opacity(reveal)
                // A button reacts only where its label is, so the label fills the bar.
                Button(action: advance) {
                    Text(displayedStage.actionTitle)
                        .frame(maxWidth: .infinity, minHeight: 54).contentShape(Rectangle())
                }
                    .font(IronroadStyle.gameFont(size: 24)).foregroundStyle(IronroadStyle.cream)
                    .background(LinearGradient(colors: [IronroadStyle.phoneBronze, IronroadStyle.phoneBronze.opacity(0.72)],
                                               startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 6))
                    .overlay { RoundedRectangle(cornerRadius: 6).stroke(IronroadStyle.phoneBevelLight, lineWidth: 1) }
                    .buttonStyle(.plain).disabled(displayedStage == .forging)
                    .opacity(displayedStage == .forging ? 0.5 : 1)
                    .accessibilityIdentifier("phone.forge.advance")
            }.padding(.horizontal, 24).padding(.bottom, 18)
        }
        .frame(width: width, height: height, alignment: .top).clipped()
    }

    /// The metal, the hammer and the sparks, on an anvil whose die is at
    /// `contact`. `energyScale` is how much larger than the iPhone's the light
    /// and the sparks are; their shapes there are its own.
    @ViewBuilder
    func work(_ motion: ForgeMotion, contact: CGPoint, scale: CGFloat, sourceY: CGFloat,
              energyScale: CGFloat = 1) -> some View {
        ForgeEnergy(motion: motion, contact: contact, sourceY: sourceY, scale: energyScale)
        ForgeMetal(motion: motion)
            .frame(width: 104 * scale, height: 104 * scale)
            .position(x: contact.x, y: contact.y - 104 * scale * 0.275)
            .opacity(receipt.forged > 0 ? 1 : 1 - shown(motion) * 0.6)
        if receipt.forged > 0 {
            ForgeBlank(motion: motion)
                .frame(width: 96 * scale, height: 96 * scale)
                .position(x: contact.x, y: contact.y - (3 + 78 * motion.coins) * scale)
                .opacity(motion.blank)
        }
        if motion.hammerOpacity > 0 {
            Ellipse().fill(.black.opacity(0.45 * motion.hammerOpacity))
                .frame(width: (70 - motion.hammerAngle * 0.45) * scale, height: 14 * scale)
                .blur(radius: 3 + motion.hammerAngle * 0.05)
                .position(x: contact.x + motion.hammerAngle * 0.5, y: contact.y + 3)
            let hammerWidth = 236 * scale
            Image("KineticsHammer").resizable().interpolation(.none)
                .frame(width: hammerWidth, height: hammerWidth * 0.929)
                .rotationEffect(.degrees(motion.hammerAngle), anchor: UnitPoint(x: 0.93, y: 0.93))
                .position(x: contact.x + hammerWidth * 0.30, y: contact.y - hammerWidth * 0.0929)
                .opacity(motion.hammerOpacity)
        }
        ForgeImpact(motion: motion, contact: contact, scale: energyScale)
    }

    /// How far the result has come into view.
    func shown(_ motion: ForgeMotion) -> Double { displayedStage == .banked ? 1 : motion.reveal }

    var headline: String {
        displayedStage == .workout ? "Your effort, ready to forge" : displayedStage == .forging
            ? "Effort, made metal" : receipt.forged > 0 ? "Made to carry you" : "Every spark counts"
    }

    var subheadline: String { displayedStage == .forging ? "At the forge" : "Workout complete" }

    var walletSummary: some View {
        VStack(spacing: 8) {
            Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.45)).frame(height: 1)
            HStack(alignment: .firstTextBaseline) {
                Text("Your pouch").font(IronroadStyle.gameFont(size: 21)).foregroundStyle(IronroadStyle.cream)
                Spacer()
                IronroadStyle.numberText(receipt.forged > 0
                    ? "\(CountFormat.whole(receipt.balanceAfter - receipt.forged)) → \(CountFormat.whole(receipt.balanceAfter))"
                    : CountFormat.whole(receipt.balanceAfter), size: 26).foregroundStyle(IronroadStyle.figure)
            }
            ProgressView(value: receipt.walletAfter.progress).tint(IronroadStyle.figure)
            IronroadStyle.numberText("\(XPFormat.whole(receipt.walletAfter.progressXP)) / 4,000 XP towards the next Kinetic", size: 15)
                .foregroundStyle(IronroadStyle.muted).frame(maxWidth: .infinity, alignment: .leading)
        }.accessibilityIdentifier("kinetics.wallet")
    }
}

/// Idempotent pause/resume: overlapping lifecycle notifications consume an
/// active interval once, and suspended wall time never advances the sequence.
struct ForgeClock {
    private(set) var accumulated: Double = 0
    private(set) var runningSince: Date?

    func elapsed(at date: Date) -> Double {
        accumulated + (runningSince.map { max(0, date.timeIntervalSince($0)) } ?? 0)
    }
    mutating func resume(at date: Date) {
        if runningSince == nil { runningSince = date }
    }
    mutating func pause(at date: Date) {
        accumulated = elapsed(at: date)
        runningSince = nil
    }
}

/// Readiness and the result hold. One tap starts a finite transformation.
enum PhoneForgeStage: CaseIterable {
    case workout, forging, banked
    var next: PhoneForgeStage? {
        switch self { case .workout: .forging; case .forging: .banked; case .banked: nil }
    }
    var actionTitle: String {
        switch self { case .workout: "Forge your effort"; case .forging: "Forging…"; case .banked: "View rewards" }
    }
    var endTime: Double {
        switch self { case .workout: 2.9; case .forging: 8.8; case .banked: 9.5 }
    }
    func animationTime(elapsed: Double) -> Double {
        let start: Double = switch self { case .workout: 0; case .forging: 3; case .banked: 8.8 }
        return min(endTime, start + max(0, elapsed))
    }
}

/// A bounded, deterministic presentation clock. No wallet or XP mutation.
struct ForgeMotion {
    let time: Double
    let makesCoins: Bool
    var phase: Double { max(0, time - 3) }
    static let contacts = [1.6, 2.8, 4.1]
    static func ease(_ value: Double) -> Double {
        let p = min(1, max(0, value))
        return p * p * (3 - 2 * p)
    }
    var countUp: Double { Self.ease(time / 1.8) }
    func skillCountUp(_ index: Int) -> Double { Self.ease((time - Double(index) * 0.07) / 1.1) }
    var fill: Double { time < 3 ? 0 : Self.ease(phase / 1.2) }
    var effortFade: Double { time < 3 ? 0 : Self.ease((phase - 0.2) / 1.0) }
    var reveal: Double { time < 3 ? 0 : Self.ease((phase - 4.85) / 0.65) }
    var caption: String {
        if !makesCoins { return phase < 1.4 ? "Gathering your effort" : "Saving your forge progress" }
        return phase < 1.3 ? "Filling the coin mould" : phase < 2.3 ? "Flattening the metal"
            : phase < 3.7 ? "Shaping the blank" : phase < 4.6 ? "Pressing into the K die" : "Kinetics forged"
    }
    var completedStrikes: Int { makesCoins ? Self.contacts.filter { phase >= $0 }.count : 0 }
    var lastContact: Double? { makesCoins ? Self.contacts.last(where: { phase >= $0 }) : nil }
    // The same blank stays on the contact plane through stamping, then
    // turns upward to expose the underside. No replacement coin fades in.
    var blank: Double { makesCoins ? Self.ease((phase - Self.contacts[1]) / 0.16) : 0 }
    var coins: Double { makesCoins ? Self.ease((phase - Self.contacts[2] - 0.12) / 0.88) : 0 }
    var coinAngle: Double { 70 + 110 * coins }
    var showsUnderside: Bool { coinAngle >= 90 }
    var impact: Double {
        makesCoins ? Self.contacts.map { max(0, 1 - abs(phase - $0) / 0.14) }.max() ?? 0 : 0
    }
    func materialWeight(_ frame: Int) -> Double {
        let first = makesCoins ? Self.ease((phase - Self.contacts[0]) / 0.16) : 0
        let second = makesCoins ? Self.ease((phase - Self.contacts[1]) / 0.16) : 0
        switch frame {
        case 0: return fill * (1 - first)
        case 1: return first * (1 - second)
        default: return second * (1 - coins)
        }
    }
    var hammerOpacity: Double {
        makesCoins ? Self.ease((phase - 0.85) / 0.28) * (1 - Self.ease((phase - 4.45) / 0.35)) : 0
    }
    var hammerAngle: Double {
        if phase < 1.28 { return 16 + 16 * Self.ease((phase - 0.85) / 0.43) }
        for (index, contact) in Self.contacts.enumerated() {
            if phase < contact - 0.32 { return 32 }
            if phase < contact {
                // Accelerate into each contact rather than oscillating like a pendulum.
                let p = (phase - contact + 0.32) / 0.32
                return 32 * (1 - p * p)
            }
            let recoilEnd = contact + 0.48
            if phase < recoilEnd || index == 2 {
                return (index == 2 ? 20 : 32) * Self.ease((phase - contact - 0.04) / 0.44)
            }
        }
        return 20
    }
}

/// Three material states share one unedited transparent atlas, one camera and
/// one contact baseline. Strikes reveal the next shape; time never skips a die.
private struct ForgeMetal: View {
    let motion: ForgeMotion
    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                ForEach(0..<2, id: \.self) { frame in
                    Image("KineticsMoltenStages").resizable().interpolation(.high)
                        .frame(width: proxy.size.width * 3, height: proxy.size.height)
                        .offset(x: -Double(frame) * proxy.size.width)
                        .opacity(motion.materialWeight(frame))
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .clipped()
            .scaleEffect(x: (0.25 + motion.fill * 0.75) * (1 + motion.impact * 0.07),
                         y: (0.25 + motion.fill * 0.75) * (1 - motion.impact * 0.22),
                         anchor: UnitPoint(x: 0.5, y: 0.775))
        }.allowsHitTesting(false)
    }
}

/// Smooth upper face and canonical stamped underside share one silhouette.
/// The textured die is baked into KineticsForgeDie; no mould shape overlays it.
private struct ForgeBlank: View {
    let motion: ForgeMotion
    var body: some View {
        ZStack {
            ZStack {
                KineticCoin()
                Circle()
                    .fill(LinearGradient(colors: [Color(red: 0.84, green: 0.61, blue: 0.25),
                        Color(red: 0.42, green: 0.27, blue: 0.10),
                        Color(red: 0.71, green: 0.47, blue: 0.17)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay { Circle().stroke(IronroadStyle.phoneBevelLight, lineWidth: 2) }
                    .padding(13)
            }.opacity(motion.showsUnderside ? 0 : 1)
            KineticCoin()
                .rotation3DEffect(.degrees(180), axis: (x: 1, y: 0, z: 0))
                .opacity(motion.showsUnderside ? 1 : 0)
        }
        .rotation3DEffect(.degrees(motion.coinAngle), axis: (x: 1, y: 0, z: 0), perspective: 0.25)
        .shadow(color: .orange.opacity(0.12), radius: 5)
        .allowsHitTesting(false)
    }
}

private struct ForgeEnergy: View {
    let motion: ForgeMotion
    let contact: CGPoint
    let sourceY: CGFloat
    var scale: CGFloat = 1
    var body: some View {
        Canvas { context, size in
            guard motion.time >= 3 else { return }
            let center = CGPoint(x: contact.x, y: contact.y - 12 * scale)
            let molten = motion.fill * (1 - motion.coins)
            // Warm spill light sits on the metal, beneath the physical mass.
            var spill = context
            spill.addFilter(.blur(radius: 9 * scale))
            spill.fill(Path(ellipseIn: CGRect(x: center.x - 75 * scale, y: contact.y - 15 * scale, width: 150 * scale, height: 40 * scale)),
                       with: .color(.orange.opacity(molten * 0.48)))
            for lane in 0..<3 {
                let side = Double(lane - 1)
                let source = CGPoint(x: center.x + side * 42 * scale, y: sourceY)
                let bend = CGPoint(x: center.x + side * 105 * scale, y: (sourceY + center.y) / 2)
                // Finite emission: individual motes arrive and stay in the mass.
                // There is no looping particle reset at the end of the pour.
                for i in 0..<42 {
                    let departure = Double(i) / 41 * 0.45 + Double(lane) * 0.06
                    let p = (motion.phase - departure) / 0.75
                    guard p > 0 && p < 1 else { continue }
                    let q = 1 - p
                    let x = q * q * source.x + 2 * q * p * bend.x + p * p * center.x
                    let y = q * q * source.y + 2 * q * p * bend.y + p * p * center.y
                    let alpha = min(1, p * 8) * min(1, (1 - p) * 12)
                    let length = (4.0 + p * 6) * scale
                    let rect = Path(CGRect(x: x.rounded(), y: y.rounded(), width: (i % 3 == 0 ? 3 : 2) * scale, height: length))
                    var glow = context
                    glow.addFilter(.shadow(color: .orange.opacity(alpha * 0.6), radius: 4 * scale))
                    glow.fill(rect, with: .color((i % 4 == 0 ? Color.white : IronroadStyle.figure).opacity(alpha)))
                }
            }
        }.allowsHitTesting(false)
    }
}

private struct ForgeImpact: View {
    let motion: ForgeMotion
    let contact: CGPoint
    var scale: CGFloat = 1
    var body: some View {
        Canvas { context, size in
            guard let strikeTime = motion.lastContact else { return }
            let life = motion.phase - strikeTime
            guard life < 0.75 else { return }
            let center = contact
            // A local hot contact flash, never a full-screen flash or shake.
            var light = context
            light.addFilter(.blur(radius: 5 * scale))
            light.fill(Path(ellipseIn: CGRect(x: center.x - 31 * scale, y: center.y - 10 * scale, width: 62 * scale, height: 16 * scale)),
                       with: .color(Color.yellow.opacity(max(0, 1 - life / 0.18) * 0.6)))
            for i in 0..<26 {
                let angle = Double(i) * 2.399 + Double(motion.completedStrikes) * 0.3
                let speed = Double(45 + (i * 23) % 80)
                let x = center.x + cos(angle) * speed * life * scale
                let y = center.y - (abs(sin(angle)) * speed * life - 85 * life * life) * scale
                let alpha = pow(max(0, 1 - life / 0.75), 1.5)
                context.fill(Path(CGRect(x: x.rounded(), y: y.rounded(), width: 2 * scale, height: (i % 3 == 0 ? 4 : 2) * scale)),
                             with: .color((i % 4 == 0 ? Color.white : .yellow).opacity(alpha)))
            }
        }.allowsHitTesting(false)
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
    @State private var proofBegan = Date()
    @State private var proofFinished = false
    private var proofTime: Double? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--ironroad-forge-time"), args.indices.contains(i + 1) else { return nil }
        return Double(args[i + 1])
    }
    var body: some View {
        NavigationStack {
            if showReceipt { KineticsRewardView(receipt: receipt) }
            else if ProcessInfo.processInfo.arguments.contains("--ironroad-forge-motion-proof") {
                // Records the actual native scene on one deterministic clock;
                // this flag exists only inside the isolated DEBUG proof route.
                TimelineView(.animation(minimumInterval: 1.0 / 60, paused: proofFinished)) { timeline in
                    let time = min(PhoneForgeStage.banked.endTime, max(0, timeline.date.timeIntervalSince(proofBegan)))
                    proof(time: time).onChange(of: time) { _, value in
                        if value >= PhoneForgeStage.banked.endTime { proofFinished = true }
                    }
                }.onAppear { proofBegan = Date() }
            }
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
                .toolbar { ToolbarItem(placement: .confirmationAction) {
                    Button("Skip") { showReceipt = true }.accessibilityIdentifier("phone.forge.skip")
                } }
    }
}
#endif
