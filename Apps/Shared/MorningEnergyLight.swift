import IronroadCore
import SwiftUI

/// The moon, its light on the way, and the ring that fills around the boot.
/// The same two sprites and ring as on the Energy card, and square motes.
struct MorningEnergyLight: View {
    struct Size {
        let moon: CGFloat
        let gap: CGFloat
        let ring: CGFloat
        let line: CGFloat
        let boot: CGFloat
        let mote: CGFloat
    }

    let moment: MorningEnergyMoment
    let elapsed: TimeInterval
    let size: Size
    let track: Color

    var body: some View {
        let share = MorningEnergyTimeline.share(at: elapsed)
        let before = RecoveryEnergyBalanceDisplay.ringFraction(moment.balanceBefore)
        let after = RecoveryEnergyBalanceDisplay.ringFraction(moment.balanceAfter)
        HStack(spacing: size.gap) {
            RecoverySleepMoonIcon().frame(width: size.moon, height: size.moon)
            ZStack {
                Circle().stroke(track, lineWidth: size.line)
                Circle().trim(from: 0, to: before + (after - before) * share)
                    .stroke(RecoveryEnergyCalculator.band(for: MorningEnergyTimeline.balance(of: moment, at: elapsed)).colour,
                            style: StrokeStyle(lineWidth: size.line, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
                RecoveryEnergyBootIcon().frame(width: size.boot, height: size.boot)
            }
            .padding(size.line / 2)
            .frame(width: size.ring, height: size.ring)
        }
        .overlay { motes }
    }

    private var motes: some View {
        Canvas { context, area in
            // The drawn moon ends here; the rest of its picture is clear.
            let from = size.moon * 0.8
            let to = size.moon + size.gap + size.line
            for mote in 0..<MorningEnergyTimeline.motes {
                guard let place = MorningEnergyTimeline.place(ofMote: mote, at: elapsed) else { continue }
                // Three heights in turn, meeting where they land.
                let lane = CGFloat(mote % 3 - 1) * size.moon * 0.3 * (1 - place)
                let side = mote % 2 == 0 ? size.mote : (size.mote * 0.7).rounded(.up)
                let square = CGRect(x: (from + (to - from) * place).rounded(), y: (area.height / 2 + lane).rounded(),
                                    width: side, height: side)
                context.fill(Path(square), with: .color(IronroadStyle.levelUp))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Runs the moment's clock from when it comes up, and stops it once the ring
/// is full. `still` holds one instant, for a photograph.
struct MorningEnergyClock<Content: View>: View {
    var still: TimeInterval?
    @ViewBuilder let content: (TimeInterval) -> Content
    @State private var began = Date()
    @State private var isFull = false

    var body: some View {
        if let still {
            content(still)
        } else {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: isFull)) { timeline in
                content(isFull ? .infinity : max(0, timeline.date.timeIntervalSince(began)))
            }
            .task {
                began = Date()
                do { try await Task.sleep(for: .seconds(MorningEnergyTimeline.settles)) } catch { return }
                isFull = true
            }
        }
    }
}

#if DEBUG
extension MorningEnergyMoment {
    #if os(watchOS)
    /// As the iPhone sends it, without how long or how deep.
    static let review = MorningEnergyMoment(
        id: "preview:moon:sleep", slept: nil, isStandardNight: false, restored: 27,
        topUp: .init(points: 3, title: "Sleep bonus"), balanceBefore: 61, balanceAfter: 91)
    #else
    static let review = MorningEnergyMoment(
        id: "preview:moon:sleep", slept: "7h 42m asleep", isStandardNight: false, restored: 27,
        topUp: .init(points: 3, title: "Deep sleep bonus"), balanceBefore: 61, balanceAfter: 91)
    #endif
    /// Sleep recovery off, and Energy nearly full.
    static let reviewStandard = MorningEnergyMoment(
        id: "preview:standard", slept: nil, isStandardNight: true, restored: 24, topUp: nil, balanceBefore: 70, balanceAfter: 94)

    /// `--ironroad-morning-review`, or `--ironroad-morning-review=standard`.
    static var requested: MorningEnergyMoment? {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--ironroad-morning-review=standard") { return reviewStandard }
        return arguments.contains("--ironroad-morning-review") ? review : nil
    }
    /// `--ironroad-morning-at 1.2` holds that instant and keeps the moment up.
    static var heldAt: TimeInterval? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let place = arguments.firstIndex(of: "--ironroad-morning-at"), arguments.indices.contains(place + 1) else { return nil }
        return TimeInterval(arguments[place + 1])
    }
}
#endif
