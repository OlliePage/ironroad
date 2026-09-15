import IronroadCore
import SwiftUI
import UIKit

/// A presentation of the immutable server receipt. Animation never writes a wallet.
struct PhoneKineticsForgeView: View {
    let awards: [WorkoutOutcomeSkillAward]
    let totalXP: Double
    let receipt: KineticsForgeReceipt
    let onContinue: () -> Void
    var previewTime: Double? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State private var began = Date()
    @State private var stage = PhoneForgeStage.workout

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || previewTime != nil)) { timeline in
                let t = previewTime ?? stage.animationTime(elapsed: timeline.date.timeIntervalSince(began))
                ZStack {
                    Image("KineticsForge").resizable().interpolation(.none)
                        .overlay(.black.opacity(0.12))
                    if !reduceMotion && !dynamicType.isAccessibilitySize {
                        liveForge(t: max(0, t), size: geometry.size)
                        VStack {
                            Spacer()
                            Button(stage.actionTitle, action: advance)
                                .buttonStyle(.borderedProminent).tint(IronroadStyle.phoneBronze)
                                .font(IronroadStyle.gameFont(size: 21))
                                .frame(minHeight: 44)
                                .accessibilityIdentifier("phone.forge.advance")
                        }.padding(.bottom, 6)
                    } else {
                        ScrollView {
                            VStack(spacing: 18) {
                                Text("WORKOUT COMPLETE")
                                    .font(IronroadStyle.gameFont(size: 25)).foregroundStyle(IronroadStyle.figure)
                                KineticsRewardView(receipt: receipt)
                                Text("+\(totalXP.formatted(.number.precision(.fractionLength(0)))) XP added to your skills")
                                    .font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.cream)
                                    .multilineTextAlignment(.center)
                                Button("Continue", action: onContinue)
                                    .buttonStyle(.borderedProminent).tint(IronroadStyle.phoneBronze)
                                    .font(IronroadStyle.gameFont(size: 22))
                                    .accessibilityIdentifier("phone.forge.continue")
                            }
                            .padding(22).background(.black.opacity(0.65)).padding(18)
                        }
                    }
                }
            }
        }
        .clipped()
        .onAppear { began = Date() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.forge.screen")
    }

    private func advance() {
        guard let next = stage.next else { onContinue(); return }
        stage = next
        began = Date()
        if !reduceMotion { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    }

    private func count(_ award: WorkoutOutcomeSkillAward, index: Int, time: Double) -> Double {
        let stagger = Double(index) * min(0.22, 1.0 / Double(max(1, awards.count)))
        let progress = min(1, max(0, (time - stagger) / 2.2))
        return award.xpAwarded * (1 - pow(1 - progress, 3))
    }

    private func liveForge(t: Double, size: CGSize) -> some View {
        let w = size.width, h = size.height
        let total = awards.enumerated().reduce(0.0) { $0 + count($1.element, index: $1.offset, time: t) }
        let rowHeight = min(39.0, h * 0.43 / Double(max(1, awards.count)))
        let pour = min(1, max(0, (t - 3) / 1.1))
        let impact = max(0, 1 - abs(t - 4.35) * 9) + max(0, 1 - abs(t - 4.95) * 9)
        return ZStack {
            VStack(spacing: 5) {
                Text(t < 3 ? "WORKOUT COMPLETE" : t < 5.4 ? "THE KINETIC FORGE" : "ENERGY, MADE METAL")
                    .font(IronroadStyle.gameFont(size: 23)).foregroundStyle(IronroadStyle.figure)
                Text("+\(total.formatted(.number.precision(.fractionLength(0)))) XP")
                    .font(IronroadStyle.gameFont(size: 40)).monospacedDigit()
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .orange.opacity(t < 3 ? 0.65 : 0.25), radius: 12)
                    .contentTransition(.numericText())
                    .animation(.linear(duration: 0.09), value: Int(total))
            }
            .position(x: w / 2, y: h * 0.085)
            VStack(spacing: 3) {
                ForEach(Array(awards.enumerated()), id: \.element.skill) { index, award in
                    HStack(spacing: 8) {
                        SkillIcon(skill: award.skill).frame(width: 27, height: 27)
                        Text(award.skill.displayName).foregroundStyle(IronroadStyle.cream)
                        Spacer(minLength: 2)
                        Text("+\(count(award, index: index, time: t).formatted(.number.precision(.fractionLength(0)))) XP")
                            .monospacedDigit().foregroundStyle(IronroadStyle.figure)
                            .contentTransition(.numericText())
                            .animation(.linear(duration: 0.09), value: Int(count(award, index: index, time: t)))
                    }
                    .font(IronroadStyle.gameFont(size: 17))
                    .padding(.horizontal, 9).frame(height: max(27, rowHeight - 3))
                    .background(.black.opacity(0.8))
                    .overlay { Rectangle().stroke(IronroadStyle.phoneBronze.opacity(0.6), lineWidth: 0.7) }
                }
            }
            .frame(width: w * 0.78)
            .position(x: w / 2, y: h * 0.17 + rowHeight * Double(awards.count) / 2)
            if t >= 3 && t < 5.4 {
                ForgeEnergyStreams(count: max(1, awards.count), t: t, pour: pour, rowHeight: rowHeight, impact: impact)
                    .blendMode(.plusLighter)
                // Spill light retains the anvil's material beneath it.
                Ellipse().fill(.orange).frame(width: w * 0.42, height: w * 0.15)
                    .blur(radius: 15).opacity(pour * (0.16 + impact * 0.24))
                    .blendMode(.screen).position(x: w * 0.5, y: h * 0.65)
            }
            if t >= 4 && t < 5.4 && receipt.forged > 0 {
                let swing = t < 4.35 ? (4.35 - t) / 0.35 : t < 4.75 ? min(1, (t - 4.35) / 0.3) : max(0, (4.95 - t) / 0.2)
                Image("KineticsHammer").resizable().interpolation(.none).scaledToFit()
                    .frame(width: w * 0.62)
                    .rotationEffect(.degrees(-35 * swing), anchor: .bottomTrailing)
                    .position(x: w * 0.69, y: h * 0.61 - swing * 25)
            }
            if t >= 5.35 && receipt.forged > 0 {
                ForEach(0..<min(7, Int(receipt.forged)), id: \.self) { index in
                    let p = min(1, max(0, (t - 5.35 - Double(index) * 0.13) / 1.1))
                    KineticCoin().frame(width: w * (0.18 - 0.07 * p))
                        .rotationEffect(.degrees(360 * p))
                        .shadow(color: .orange.opacity(0.7), radius: 8)
                        .position(x: w * (0.5 + 0.23 * p), y: h * (0.65 + 0.2 * p) - sin(p * .pi) * h * 0.21)
                        .opacity(p >= 1 ? 0 : 1)
                }
            }
            VStack(spacing: 3) {
                if t >= 5.35 {
                    Text(receipt.forged > 0 ? "+\(receipt.forged) Kinetics forged" : "Your effort carries forward")
                        .font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.figure)
                }
                KineticsWalletView(wallet: t >= 7.1 ? receipt.walletAfter : .init(
                    balance: receipt.balanceAfter - receipt.forged, remainderUnits: receipt.remainderBefore))
            }
            .frame(width: w * 0.76).position(x: w / 2, y: h * 0.82)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Forging workout energy. \(Int(totalXP)) XP earned. \(receipt.forged) Kinetics forged.")
    }
}

/// Each phase is held until an explicit tap. The forge loops without banking again.
enum PhoneForgeStage: CaseIterable {
    case workout, forging, banked
    var next: PhoneForgeStage? {
        switch self { case .workout: .forging; case .forging: .banked; case .banked: nil }
    }
    var actionTitle: String {
        switch self { case .workout: "Forge"; case .forging: "Collect"; case .banked: "Continue" }
    }
    func animationTime(elapsed: Double) -> Double {
        let slowTime = max(0, elapsed) * 0.5
        switch self {
        case .workout: return min(2.9, slowTime)
        case .forging: return 3 + slowTime.truncatingRemainder(dividingBy: 2.35)
        case .banked: return min(7.5, 5.35 + slowTime)
        }
    }
}

private struct ForgeEnergyStreams: View {
    let count: Int
    let t: Double
    let pour: Double
    let rowHeight: Double
    let impact: Double
    var body: some View {
        Canvas { context, size in
            let target = CGPoint(x: size.width * 0.5, y: size.height * 0.65)
            for i in 0..<count {
                let source = CGPoint(x: size.width * 0.77, y: size.height * 0.17 + Double(i) * rowHeight + rowHeight / 2)
                let control = CGPoint(x: size.width * (i % 2 == 0 ? 0.3 : 0.86), y: target.y - 55)
                // Broken, square embers share the raster art's coarse grain.
                for j in 0..<95 {
                    let phase = (Double(j) / 95 + t * 0.48).truncatingRemainder(dividingBy: 1)
                    guard phase < min(1, pour * 1.5) else { continue }
                    let q = 1 - phase
                    let jitter = sin(Double(j * 13 + i * 7)) * 3
                    let x = q*q*source.x + 2*q*phase*control.x + phase*phase*target.x + jitter
                    let y = q*q*source.y + 2*q*phase*control.y + phase*phase*target.y
                    let side = Double((j + i) % 3 + 1)
                    let rect = Path(CGRect(x: floor(x / 2) * 2, y: floor(y / 2) * 2, width: side, height: side * 1.5))
                    var glow = context
                    glow.addFilter(.shadow(color: .orange.opacity(0.6), radius: 4))
                    glow.fill(rect, with: .color(j % 4 == 0 ? .white.opacity(0.85) : .orange))
                    context.fill(rect, with: .color(.yellow.opacity(j % 3 == 0 ? 0.9 : 0.5)))
                }
            }
            // A coarse, variegated molten surface with a dark broken rim.
            let rx = size.width * 0.091, ry = size.width * 0.032
            for x in stride(from: -rx, through: rx, by: 2) {
                for y in stride(from: -ry, through: ry, by: 2) {
                    let edge = x*x/(rx*rx) + y*y/(ry*ry)
                    let grain = (sin(x * 1.73 + y * 2.39 + floor(t * 8)) + 1) / 2
                    guard edge < 0.94 + grain * 0.06 else { continue }
                    let color: Color = edge > 0.73 ? .orange : grain > 0.7 ? .white : .yellow
                    context.fill(Path(CGRect(x: target.x + x, y: target.y + y, width: 2, height: 2)),
                                 with: .color(color.opacity(pour * (edge > 0.73 ? 0.5 : 0.65 + grain * 0.3))))
                }
            }
            for i in 0..<65 {
                let life = (t * 0.8 + Double(i) * 0.137).truncatingRemainder(dividingBy: 1)
                let angle = Double(i) * 2.399
                let radius = (25 + impact * 110) * life
                let x = target.x + cos(angle) * radius
                let y = target.y + sin(angle) * radius - life * 55
                let side = Double(i % 3 + 1)
                context.fill(Path(CGRect(x: x, y: y, width: side, height: side)),
                             with: .color(.yellow.opacity((1 - life) * pour)))
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

#if DEBUG
/// Explicit isolated Simulator art proof; not reachable from the shipping app.
struct PhoneForgeProof: View {
    private let receipt = try! Kinetics.forge(xp: 26_000, bankedUnits: 0)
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
                PhoneKineticsForgeView(awards: zip([Skill.chest, .back, .quads], [9000.0, 9000, 8000]).map {
                    .init(skill: $0, xpAwarded: $1, totalXPBefore: 0, totalXPAfter: $1,
                          levelBefore: 1, levelAfter: LevelCurve.level(forXP: Int($1)))
                }, totalXP: 26_000, receipt: receipt, onContinue: { showReceipt = true }, previewTime: proofTime)
                .toolbar { ToolbarItem(placement: .confirmationAction) {
                    Button("Skip") { showReceipt = true }.accessibilityIdentifier("phone.forge.skip")
                } }
            }
        }.preferredColorScheme(.dark)
    }
}
#endif
