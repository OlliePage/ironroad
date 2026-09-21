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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.scenePhase) private var scenePhase
    @State private var began = Date()
    @State private var elapsed: Double = 0
    @State private var visible = false
    @State private var settled = false
    @State private var strikesPlayed = 0
    @State private var stage = PhoneForgeStage.workout

    private var displayedStage: PhoneForgeStage {
        guard let previewTime else { return stage }
        return previewTime < 3 ? .workout : previewTime < 9.85 ? .forging : .banked
    }

    private var hasForged: Bool {
        displayedStage == .banked || (previewTime.map { $0 >= 9.5 } ?? (stage == .forging && settled))
    }

    private var staticPresentation: Bool { reduceMotion || dynamicType.isAccessibilitySize }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 6) {
                    Text("THE KINETIC FORGE")
                        .font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.header)
                    Text("Effort, made metal")
                        .font(IronroadStyle.gameFont(size: 30)).foregroundStyle(IronroadStyle.figure)
                    Text("+\(totalXP.formatted(.number.precision(.fractionLength(0)))) workout XP")
                        .font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.cream)
                }
                if staticPresentation {
                    KineticsRewardView(receipt: receipt)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 60,
                        paused: !visible || scenePhase != .active || settled || stage == .workout || previewTime != nil)) { timeline in
                        let time = previewTime ?? stage.animationTime(elapsed: elapsed + timeline.date.timeIntervalSince(began))
                        forgeScene(time: time)
                            .onChange(of: time) { _, value in
                                let count = ForgeMotion(time: value, makesCoins: receipt.forged > 0).completedStrikes
                                if stage == .forging, previewTime == nil, receipt.forged > 0,
                                   count > strikesPlayed {
                                    strikesPlayed = count
                                    UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.7)
                                }
                                if value >= stage.endTime { settled = true }
                            }
                    }
                    VStack(spacing: 7) {
                        Text(displayedStage == .workout ? "Your effort is ready" : !hasForged ? "Forging your effort"
                            : receipt.forged > 0 ? "+\(receipt.forged.formatted()) Kinetics forged" : "Your effort carries forward")
                            .font(IronroadStyle.gameFont(size: 25)).foregroundStyle(IronroadStyle.figure)
                        Text(receipt.forged > 0 ? "Workout XP becomes Kinetics." : "Every spark counts towards your next Kinetic.")
                            .font(.system(size: 13)).foregroundStyle(IronroadStyle.cream)
                            .multilineTextAlignment(.center)
                    }
                    KineticsWalletView(wallet: displayedStage == .banked
                        ? receipt.walletAfter : .init(balance: receipt.balanceAfter - receipt.forged,
                                                     remainderUnits: receipt.remainderBefore))
                }
                Button(staticPresentation ? "Continue" : displayedStage.actionTitle, action: advance)
                    .font(IronroadStyle.gameFont(size: 23))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .buttonStyle(.borderedProminent).tint(IronroadStyle.phoneBronze)
                    .accessibilityIdentifier(staticPresentation ? "phone.forge.continue" : "phone.forge.advance")
            }
            .padding(20).frame(maxWidth: 480).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(IronroadStyle.background)
        .onAppear { began = Date(); visible = true }
        .onDisappear {
            if visible && scenePhase == .active { elapsed += Date().timeIntervalSince(began) }
            visible = false
        }
        .onChange(of: scenePhase) { old, new in
            if old == .active && visible { elapsed += Date().timeIntervalSince(began) }
            if new == .active && visible { began = Date() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.forge.screen")
    }

    private func advance() {
        guard !staticPresentation, let next = stage.next else { onContinue(); return }
        stage = next
        began = Date()
        elapsed = 0
        settled = false
        strikesPlayed = 0
        if !reduceMotion { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
    }

    private func forgeScene(time: Double) -> some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let motion = ForgeMotion(time: time, makesCoins: receipt.forged > 0)
            let hammerWidth = min(206.0, w * 0.56)
            ZStack {
                // Every effect, shadow and contact point shares the anvil's
                // coordinate space. The scene cannot cover labels or controls.
                Image("KineticsForge").resizable().interpolation(.none)
                    .frame(width: w, height: w * 1.5)
                    .position(x: w / 2, y: 166 - w * 0.225)
                ForgeEnergy(motion: motion)
                ForgeMetal(motion: motion)
                    .frame(width: 112, height: 112)
                    .position(x: w / 2, y: 166 - 112 * 0.275)
                if time >= 3 && motion.phase < 2.5 {
                    Text("WORKOUT XP").font(IronroadStyle.gameFont(size: 16))
                        .foregroundStyle(IronroadStyle.cream)
                        .shadow(color: .orange, radius: 8)
                        .opacity(1 - ForgeMotion.ease((motion.phase - 1.9) / 0.5))
                        .position(x: w / 2, y: 30)
                }
                if motion.coins > 0 {
                    // A small stack forms in the same place as the molten mass;
                    // its face rises into view instead of flying across the UI.
                    ForEach(0..<min(3, Int(receipt.forged)), id: \.self) { index in
                        let back = Double(min(3, Int(receipt.forged)) - 1 - index)
                        KineticCoin().frame(width: 64, height: 64)
                            .brightness(-back * 0.09)
                            .scaleEffect(x: 1, y: 0.36 + motion.coins * 0.64)
                            .opacity(motion.coins)
                            .position(x: w / 2 + back * 9 * motion.coins,
                                      y: 156 - 30 * motion.coins - back * 5 * motion.coins)
                    }
                }
                if motion.hammerOpacity > 0 {
                    Ellipse().fill(.black.opacity(0.45 * motion.hammerOpacity))
                        .frame(width: 70 - motion.hammerAngle * 0.45, height: 14)
                        .blur(radius: 3 + motion.hammerAngle * 0.05)
                        .position(x: w / 2 + motion.hammerAngle * 0.5, y: 169)
                    Image("KineticsHammer").resizable().interpolation(.none)
                        .frame(width: hammerWidth, height: hammerWidth * 0.929)
                        .rotationEffect(.degrees(motion.hammerAngle), anchor: UnitPoint(x: 0.93, y: 0.93))
                        .position(x: w / 2 + hammerWidth * 0.30, y: 157 - hammerWidth * 0.0929)
                        .opacity(motion.hammerOpacity)
                }
                ForgeImpact(motion: motion)
            }
        }
        .frame(height: 252).clipped()
        .overlay { Rectangle().stroke(IronroadStyle.phoneBronze.opacity(0.7), lineWidth: 1) }
        .accessibilityHidden(true)
    }
}

/// Each phase ends in a held pose. Nothing loops or advances without a tap.
enum PhoneForgeStage: CaseIterable {
    case workout, forging, banked
    var next: PhoneForgeStage? {
        switch self { case .workout: .forging; case .forging: .banked; case .banked: nil }
    }
    var actionTitle: String {
        switch self { case .workout: "Forge"; case .forging: "Collect"; case .banked: "View rewards" }
    }
    var endTime: Double {
        switch self { case .workout: 2.9; case .forging: 9.8; case .banked: 10.55 }
    }
    func animationTime(elapsed: Double) -> Double {
        let start: Double = switch self { case .workout: 0; case .forging: 3; case .banked: 9.85 }
        return min(endTime, start + max(0, elapsed))
    }
}

/// A bounded, deterministic presentation clock. No wallet or XP mutation.
struct ForgeMotion {
    let time: Double
    let makesCoins: Bool
    var phase: Double { max(0, time - 3) }
    static let contacts = [3.14, 4.32, 5.5]
    static func ease(_ value: Double) -> Double {
        let p = min(1, max(0, value))
        return p * p * (3 - 2 * p)
    }
    var fill: Double { time < 3 ? 0 : Self.ease(phase / 1.9) }
    var completedStrikes: Int { makesCoins ? Self.contacts.filter { phase >= $0 }.count : 0 }
    var lastContact: Double? { makesCoins ? Self.contacts.last(where: { phase >= $0 }) : nil }
    var coins: Double { makesCoins ? Self.ease((phase - Self.contacts[2] - 0.12) / 0.9) : 0 }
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
        makesCoins ? Self.ease((phase - 1.8) / 0.3) * (1 - Self.ease((phase - 6.15) / 0.35)) : 0
    }
    var hammerAngle: Double {
        if phase < 2.7 { return 16 + 16 * Self.ease((phase - 1.8) / 0.9) }
        for (index, contact) in Self.contacts.enumerated() {
            if phase < contact - 0.26 { return 32 }
            if phase < contact {
                // Accelerate into each contact rather than oscillating like a pendulum.
                let p = (phase - contact + 0.26) / 0.26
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
                ForEach(0..<3, id: \.self) { frame in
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
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct ForgeEnergy: View {
    let motion: ForgeMotion
    var body: some View {
        Canvas { context, size in
            guard motion.time >= 3 else { return }
            let center = CGPoint(x: size.width / 2, y: 151)
            let molten = motion.fill * (1 - motion.coins)
            // Warm spill light sits on the metal, beneath the physical mass.
            var spill = context
            spill.addFilter(.blur(radius: 9))
            spill.fill(Path(ellipseIn: CGRect(x: center.x - 57, y: 148, width: 114, height: 31)),
                       with: .color(.orange.opacity(molten * 0.48)))
            for lane in 0..<3 {
                let side = Double(lane - 1)
                let source = CGPoint(x: center.x + side * 42, y: 48)
                let bend = CGPoint(x: center.x + side * 90, y: 95)
                // Finite emission: individual motes arrive and stay in the mass.
                // There is no looping particle reset at the end of the pour.
                for i in 0..<42 {
                    let departure = Double(i) / 41 * 1.15 + Double(lane) * 0.06
                    let p = (motion.phase - departure) / 1.05
                    guard p > 0 && p < 1 else { continue }
                    let q = 1 - p
                    let x = q * q * source.x + 2 * q * p * bend.x + p * p * center.x
                    let y = q * q * source.y + 2 * q * p * bend.y + p * p * center.y
                    let alpha = min(1, p * 8) * min(1, (1 - p) * 12)
                    let length = 4.0 + p * 6
                    let rect = Path(CGRect(x: x.rounded(), y: y.rounded(), width: i % 3 == 0 ? 3 : 2, height: length))
                    var glow = context
                    glow.addFilter(.shadow(color: .orange.opacity(alpha * 0.6), radius: 4))
                    glow.fill(rect, with: .color((i % 4 == 0 ? Color.white : IronroadStyle.figure).opacity(alpha)))
                }
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct ForgeImpact: View {
    let motion: ForgeMotion
    var body: some View {
        Canvas { context, size in
            guard let contact = motion.lastContact else { return }
            let life = motion.phase - contact
            guard life < 0.75 else { return }
            let center = CGPoint(x: size.width / 2, y: 161)
            // A local hot contact flash, never a full-screen flash or shake.
            var light = context
            light.addFilter(.blur(radius: 5))
            light.fill(Path(ellipseIn: CGRect(x: center.x - 31, y: 151, width: 62, height: 16)),
                       with: .color(Color.yellow.opacity(max(0, 1 - life / 0.18) * 0.6)))
            for i in 0..<26 {
                let angle = Double(i) * 2.399 + Double(motion.completedStrikes) * 0.3
                let speed = Double(45 + (i * 23) % 80)
                let x = center.x + cos(angle) * speed * life
                let y = center.y - abs(sin(angle)) * speed * life + 85 * life * life
                let alpha = pow(max(0, 1 - life / 0.75), 1.5)
                context.fill(Path(CGRect(x: x.rounded(), y: y.rounded(), width: 2, height: i % 3 == 0 ? 4 : 2)),
                             with: .color((i % 4 == 0 ? Color.white : .yellow).opacity(alpha)))
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

#if DEBUG
/// Explicit isolated Simulator art proof; not reachable from the shipping app.
struct PhoneForgeProof: View {
    private let receipt = try! Kinetics.forge(xp: 46_208.02, bankedUnits: 78_875_000)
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
    }

    private func proof(time: Double?) -> some View {
        PhoneKineticsForgeView(awards: zip([Skill.chest, .back, .shoulders, .biceps, .triceps, .forearms, .quads, .hamstrings, .glutes],
                    [3965.11, 22856.5, 3884.28, 1214.24, 1832.19, 1214.24, 1946.66, 2059.88, 7235.53]).map {
                    .init(skill: $0, xpAwarded: $1, totalXPBefore: 0, totalXPAfter: $1,
                          levelBefore: 1, levelAfter: LevelCurve.level(forXP: Int($1)))
                }, totalXP: 46_208.02, receipt: receipt, onContinue: { showReceipt = true }, previewTime: time)
                .toolbar { ToolbarItem(placement: .confirmationAction) {
                    Button("Skip") { showReceipt = true }.accessibilityIdentifier("phone.forge.skip")
                } }
    }
}
#endif
