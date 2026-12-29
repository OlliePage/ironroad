import IronroadCore
import SwiftUI

/// Last night and what it did to Energy, over the top of Home. A tap puts it away.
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
                    Text(MorningEnergyCopy.title(moment))
                        .font(IronroadStyle.gameFont(size: isPad ? 24 : 21)).foregroundStyle(moment.titleColour)
                    if let line = MorningEnergyCopy.line(moment) {
                        Text(line).font(IronroadStyle.gameFont(size: small)).foregroundStyle(IronroadStyle.cream)
                    }
                    if let note = MorningEnergyCopy.note(moment) {
                        Text(note).font(IronroadStyle.gameFont(size: small))
                            .foregroundStyle(moment.isPoor ? IronroadStyle.cream : IronroadStyle.progress)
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
    /// True until Home has looked for one after the app was opened, and has
    /// shown what it found. Whatever comes up next waits for it.
    @Binding var isDue: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var showing: MorningEnergyMoment?

    /// One look for each time Home comes into view, and as Energy changes.
    private struct Look: Equatable {
        let mayShow: Bool
        let night: String?
        let isRefreshing: Bool
    }

    /// Long enough for Home to be seen first.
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
        .task(id: Look(mayShow: mayShow, night: store.morning?.id, isRefreshing: store.isRefreshing)) {
            guard mayShow, showing == nil else { return }
            do { try await Task.sleep(for: .seconds(Self.waits)) } catch { return }
            if store.morning != nil { isDue = true }
            showing = store.takeMorning()
            if showing == nil, !store.isRefreshing { isDue = false }
        }
        .task(id: showing) {
            guard showing != nil, held == nil else { return }
            do { try await Task.sleep(for: .seconds(MorningEnergyTimeline.stays)) } catch { return }
            showing = nil
        }
        // Another page, a result or the app put away ends it.
        .onChange(of: mayShow) { _, may in if !may { showing = nil } }
        .onChange(of: showing == nil) { _, hasGone in if hasGone, mayShow { isDue = false } }
        .onChange(of: scenePhase) { _, phase in if phase == .background { isDue = true } }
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
    #Preview("Morning · every kind") {
        VStack(spacing: 16) {
            PhoneMorningEnergyNotice(moment: .good, still: 1.2, putAway: {})
            ForEach(MorningEnergyMoment.samples) { PhoneMorningEnergyNotice(moment: $0, still: 9, putAway: {}) }
        }
        .padding(15)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(IronroadStyle.background)
        .preferredColorScheme(.dark)
    }
#endif
