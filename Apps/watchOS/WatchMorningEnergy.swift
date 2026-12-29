import IronroadCore
import SwiftUI

/// Last night and what it did to Energy, over the launcher as the app opens. The iPhone
/// sends the points and never how long the player slept, so neither is said.
struct WatchMorningEnergy: View {
    let moment: MorningEnergyMoment
    var still: TimeInterval?
    let putAway: () -> Void

    var body: some View {
        Button(action: putAway) {
            VStack(spacing: 5) {
                MorningEnergyClock(still: still) { elapsed in
                    MorningEnergyLight(moment: moment, elapsed: elapsed,
                                       size: .init(moon: 52, gap: 8, ring: 66, line: 5, boot: 44, mote: 3),
                                       track: WatchMasterStyle.raised)
                }
                .padding(.bottom, 4)
                Text(MorningEnergyCopy.title(moment)).font(IronroadStyle.gameFont(size: 19))
                    .foregroundStyle(moment.kind == .restored || moment.kind == .alreadyFull ? WatchMasterStyle.gold : moment.titleColour)
                if let line = MorningEnergyCopy.line(moment) {
                    Text(line).foregroundStyle(WatchMasterStyle.cream)
                        .font(IronroadStyle.gameFont(size: moment.isStandardNight || moment.kind == .unrecorded ? 15 : 24))
                }
                if let note = MorningEnergyCopy.note(moment) {
                    Text(note).font(IronroadStyle.gameFont(size: 15)).foregroundStyle(WatchMasterStyle.cream)
                }
                Text(MorningEnergyCopy.balance(moment)).font(IronroadStyle.gameFont(size: 15)).foregroundStyle(WatchMasterStyle.muted)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(WatchMasterStyle.background)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .ignoresSafeArea()
        .accessibilityIdentifier("watch.energy.morning")
    }
}

/// Looks for the night in what the iPhone last sent, whenever the launcher
/// comes into view, and shows it once.
struct WatchMorningEnergyOverlay: View {
    @ObservedObject var settings: ConnectionSettings
    let mayShow: Bool
    /// True until the launcher has looked for one after the app was opened, and
    /// has shown what it found. A level lost waits for it.
    @Binding var isDue: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var showing: MorningEnergyMoment?

    /// One look for each opening of the launcher and each word from the iPhone.
    private struct Look: Equatable {
        let mayShow: Bool
        let account: String
        let revision: Int64
    }
    /// The iPhone's answer to the app being opened usually comes within this.
    private static let waits: TimeInterval = 1

    var body: some View {
        ZStack {
            if let showing {
                WatchMorningEnergy(moment: showing, still: held) { self.showing = nil }
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: showing)
        .task(id: Look(mayShow: mayShow, account: settings.accountScope, revision: settings.recoveryEnergySnapshot.revision)) {
            guard mayShow, showing == nil else { return }
            do { try await Task.sleep(for: .seconds(Self.waits)) } catch { return }
            guard let morning else {
                isDue = false
                return
            }
            isDue = true
            showing = morning
            MorningEnergyMemory.record(morning.kind, at: Date(), account: settings.accountScope, in: .standard)
        }
        .task(id: showing) {
            guard showing != nil, held == nil else { return }
            do { try await Task.sleep(for: .seconds(MorningEnergyTimeline.stays)) } catch { return }
            showing = nil
        }
        .onChange(of: mayShow) { _, may in if !may { showing = nil } }
        .onChange(of: showing == nil) { _, hasGone in if hasGone, mayShow { isDue = false } }
        .onChange(of: scenePhase) { _, phase in if phase == .background { isDue = true } }
        .onChange(of: settings.accountScope) { showing = nil }
    }

    private var morning: MorningEnergyMoment? {
        #if DEBUG
        if let requested = MorningEnergyMoment.requested { return requested }
        #endif
        let snapshot = settings.recoveryEnergySnapshot
        guard snapshot.storeInstanceID != "uninitialised" else { return nil }
        return MorningEnergyMoment.latest(
            in: snapshot.entries, usual: snapshot.usualNight,
            readsSleep: snapshot.sleepState != .notEnabled && snapshot.sleepState != .unavailable,
            sleepWasRead: snapshot.sleepState == .active || snapshot.sleepState == .enabledNoData,
            shown: MorningEnergyMemory.shown(account: settings.accountScope, in: .standard),
            asOf: snapshot.refreshedAt, now: Date(), timeZone: .current)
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
    #Preview("Morning · on its way") { WatchMorningEnergy(moment: .good.asSentToTheWatch, still: 1.2, putAway: {}) }
    #Preview("Morning · a poor night") { WatchMorningEnergy(moment: .poor.asSentToTheWatch, still: 9, putAway: {}) }
    #Preview("Morning · nothing recorded") { WatchMorningEnergy(moment: .unrecorded, still: 9, putAway: {}) }
#endif
