import IronroadCore
import SwiftUI

/// Last night refilling Energy, over the top of Home. A tap puts it away.
struct PhoneMorningEnergyNotice: View {
    let moment: MorningEnergyMoment
    var still: TimeInterval?
    let putAway: () -> Void
    @Environment(\.shellLayout) private var layout
    private var isPad: Bool { layout.style == .pad }

    var body: some View {
        Button(action: putAway) {
            HStack(spacing: isPad ? 18 : 12) {
                MorningEnergyClock(still: still) { elapsed in
                    MorningEnergyLight(moment: moment, elapsed: elapsed,
                                       size: isPad ? .init(moon: 80, gap: 20, ring: 84, line: 8, boot: 56, mote: 5)
                                           : .init(moon: 56, gap: 14, ring: 62, line: 6, boot: 43, mote: 4),
                                       track: IronroadStyle.inset)
                }
                VStack(alignment: .leading, spacing: isPad ? 5 : 3) {
                    Text(MorningEnergyCopy.title)
                        .font(IronroadStyle.gameFont(size: isPad ? 24 : 21)).foregroundStyle(IronroadStyle.figure)
                    Text(MorningEnergyCopy.line(moment))
                        .font(IronroadStyle.gameFont(size: small)).foregroundStyle(IronroadStyle.cream)
                    if let topUp = MorningEnergyCopy.topUp(moment) {
                        Text(topUp).font(IronroadStyle.gameFont(size: small)).foregroundStyle(IronroadStyle.progress)
                    }
                    Text(MorningEnergyCopy.balance(moment))
                        .font(IronroadStyle.gameFont(size: small + 1)).foregroundStyle(IronroadStyle.levelUp)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, isPad ? 18 : 12).padding(.vertical, isPad ? 14 : 10)
            .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze, cornerRadius: 7, seed: 9_720, shadow: true)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover(cornerRadius: 7)
        .accessibilityIdentifier("phone.energy.morning")
    }

    private var small: CGFloat { isPad ? PadPanes.Size.small : 15 }
}

/// Brings the morning up once Home is in view with nothing over it, and takes
/// it away again. The store says which night, and forgets it once it shows.
struct PhoneMorningEnergyOverlay: View {
    @ObservedObject var store: RecoveryEnergyStore
    let mayShow: Bool
    @State private var showing: MorningEnergyMoment?

    /// Long enough for Home to be seen first, and for a visitor or a finished
    /// diary to take the page before it.
    private static let waits: TimeInterval = 0.8

    var body: some View {
        // Not a Group: with nothing in it, one would never start the tasks below.
        ZStack {
            if let showing {
                PhoneMorningEnergyNotice(moment: showing, still: held) { self.showing = nil }
                    .transition(.offset(y: -160).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.3), value: showing)
        .task(id: mayShow ? store.morning?.id : nil) {
            guard mayShow, store.morning != nil else { return }
            do { try await Task.sleep(for: .seconds(Self.waits)) } catch { return }
            if let morning = store.takeMorning() { showing = morning }
        }
        .task(id: showing) {
            guard showing != nil, held == nil else { return }
            do { try await Task.sleep(for: .seconds(MorningEnergyTimeline.stays)) } catch { return }
            showing = nil
        }
        // Another page, a result or the app put away ends it.
        .onChange(of: mayShow) { _, may in if !may { showing = nil } }
    }

    private var held: TimeInterval? {
        #if DEBUG
        MorningEnergyMoment.heldAt
        #else
        nil
        #endif
    }
}

#if DEBUG && canImport(PreviewsMacros)
    #Preview("Morning · on its way, full, a standard night") {
        VStack(spacing: 16) {
            PhoneMorningEnergyNotice(moment: .review, still: 1.2, putAway: {})
            PhoneMorningEnergyNotice(moment: .review, still: 9, putAway: {})
            PhoneMorningEnergyNotice(moment: .reviewStandard, still: 9, putAway: {})
        }
        .padding(15)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(IronroadStyle.background)
        .preferredColorScheme(.dark)
    }
#endif
