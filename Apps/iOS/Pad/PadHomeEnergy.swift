import IronroadCore
import SwiftUI

/// Energy: the balance and what it is worth, sleep, every recent change and
/// how the rules go, all in view at once.
struct PadHomeEnergy: View {
    @ObservedObject var store: RecoveryEnergyStore
    let home: PhoneHomeScreen
    var knownAt: Date?
    let back: (() -> Void)?
    let size: CGSize

    private var isRoomy: Bool { size.width >= 700 }
    /// An iPad held upright has the height to say it all larger.
    private var isTall: Bool { size.height >= 960 }

    var body: some View {
        VStack(alignment: .leading, spacing: PadPanes.gap) {
            HStack(spacing: 8) {
                if let back { PadHomeBack(action: back) }
                PadHomePageTitle(name: "Energy")
                    .frame(minHeight: 44)
            }
            HStack(spacing: PadPanes.gap) {
                balance.frame(maxWidth: .infinity)
                sleep.frame(width: ((size.width - PadPanes.gap) * (isRoomy ? 0.48 : 0.42)).rounded())
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: PadPanes.gap) {
                changes
                rules.frame(width: ((size.width - PadPanes.gap) * (isRoomy ? 0.48 : 0.5)).rounded())
            }
            .frame(maxHeight: .infinity)
            if let error = store.errorMessage {
                PhoneHomeNotice(message: error).accessibilityIdentifier("phone.energy.error")
            }
        }
        .containerIdentifier("phone.energy.detail")
    }

    private var balance: some View {
        HStack(spacing: isRoomy ? 20 : 14) {
            PadHomeEnergyRing(store: store, size: isRoomy ? 164 : 116, line: isRoomy ? 13 : 10, boot: isRoomy ? 110 : 76)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(verbatim: store.isKnown ? RecoveryEnergyBalanceDisplay.text(store.balance) : "—").font(IronroadStyle.gameFont(size: isRoomy ? 52 : 44))
                        .foregroundStyle(RecoveryEnergyBalanceDisplay.colour(store.balance, otherwise: IronroadStyle.figure))
                    Text("/100").font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.muted)
                }
                .lineLimit(1).fixedSize()
                if store.isKnown {
                    Text(store.band.displayName.uppercased()).font(IronroadStyle.gameFont(size: 20)).lineLimit(1)
                        .foregroundStyle(store.band.colour)
                }
                if let headline = home.energyHeadline(balance: store.balance) {
                    Text(headline.words).font(IronroadStyle.font(.label, size: PadPanes.Size.caption)).foregroundStyle(headline.colour)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let knownAt {
                    Text(EnergyFollowingCopy.nightMissing(asOf: knownAt)).font(IronroadStyle.font(.label, size: PadPanes.Size.caption))
                        .foregroundStyle(IronroadStyle.muted).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("phone.energy.following")
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
        .padHomeCard(seed: 4_500, padding: isRoomy ? 20 : 14)
        .accessibilityIdentifier("phone.energy.balance")
    }

    private var sleepColour: Color {
        switch store.sleepState {
        case .active: store.sleepIsMissing ? IronroadStyle.cream : IronroadStyle.progress
        case .needsAttention, .unavailable: IronroadStyle.lagging
        case .notEnabled, .enabledNoData: IronroadStyle.cream
        }
    }

    private var sleep: some View {
        let row = isRoomy ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        return row {
            RecoverySleepMoonIcon().frame(width: isRoomy ? 88 : 44, height: isRoomy ? 88 : 44)
            VStack(alignment: .leading, spacing: 8) {
                Text(PhoneEnergyCopy.sleepRecovery).font(IronroadStyle.gameFont(size: isRoomy ? 20 : 18)).foregroundStyle(IronroadStyle.cream)
                Text(store.sleepTitle).font(IronroadStyle.gameFont(size: isRoomy ? 18 : 16)).foregroundStyle(sleepColour)
                Text(PhoneEnergyCopy.sleepSettings).font(IronroadStyle.font(.body, size: PadPanes.Size.caption))
                    .foregroundStyle(IronroadStyle.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padHomeCard(seed: 4_570, padding: isRoomy ? 20 : 14)
        .accessibilityIdentifier("phone.energy.sleep")
    }

    private var changes: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(PhoneEnergyCopy.recentChanges, colour: IronroadStyle.muted, size: PadPanes.Size.caption)
            ScrollView {
                if store.recentRows.isEmpty {
                    VStack(spacing: 14) {
                        RecoveryEnergyBootIcon().frame(width: 88, height: 88).opacity(0.7)
                        Text(PhoneEnergyCopy.emptyHistory).font(IronroadStyle.font(.body, size: 18)).foregroundStyle(IronroadStyle.muted)
                            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: 280)
                    }
                    .frame(maxWidth: .infinity)
                    .containerRelativeFrame(.vertical)
                    .accessibilityIdentifier("phone.energy.history.empty")
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(store.recentRows) { past in
                            if past.id != store.recentRows.first?.id { Rectangle().fill(PadHomeStone.rule).frame(height: 1) }
                            if let entry = past.entry { row(entry) } else { carriedRow(past) }
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .contentMargins(.bottom, 0, for: .scrollContent)
            .refreshable { await store.refresh() }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(IronroadStyle.inset.opacity(0.78), in: RoundedRectangle(cornerRadius: PadHomeStone.corner))
        .overlay { RoundedRectangle(cornerRadius: PadHomeStone.corner).strokeBorder(PadHomeStone.brownEdge, lineWidth: 1) }
    }

    private func row(_ entry: RecoveryEnergyLedgerEntry) -> some View {
        HStack(spacing: 12) {
            RecoveryEnergySourceIcon(kind: entry.kind).frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 5) {
                Text(entry.rowTitle).font(IronroadStyle.gameFont(size: 19)).foregroundStyle(IronroadStyle.cream).lineLimit(1)
                Text(entry.rowDetail).font(IronroadStyle.font(.body, size: PadPanes.Size.caption)).foregroundStyle(IronroadStyle.muted)
                    .lineLimit(2)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 5) {
                IronroadStyle.numberText(entry.signedAppliedChange, size: 22)
                    .foregroundStyle(entry.appliedDelta < 0 ? IronroadStyle.decayText : IronroadStyle.progress)
                Text("\(entry.balanceBefore) → \(entry.balanceAfter)").font(IronroadStyle.gameFont(size: PadPanes.Size.caption))
                    .foregroundStyle(IronroadStyle.muted)
            }
            .fixedSize()
        }
        .padding(.vertical, 6)
        .frame(minHeight: isTall ? 84 : 60)
        .accessibilityIdentifier("phone.energy.history.\(entry.id)")
    }

    /// Where the balance was carried on from another reading.
    private func carriedRow(_ past: RecoveryEnergyPastRow) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(EnergyFollowingCopy.title(past.kind)).font(IronroadStyle.gameFont(size: 19))
                    .fixedSize(horizontal: false, vertical: true)
                Text(past.at.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
                    .font(IronroadStyle.font(.body, size: PadPanes.Size.caption)).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(verbatim: EnergyFollowingCopy.balance(past)).font(IronroadStyle.gameFont(size: PadPanes.Size.caption)).fixedSize()
        }
        .foregroundStyle(IronroadStyle.muted)
        .padding(.vertical, 6)
        .frame(minHeight: isTall ? 84 : 60)
        .accessibilityIdentifier("phone.energy.history.\(past.id)")
    }

    private var rules: some View {
        let canWrite = home.settings.writeConfiguration != nil
        return PadHomeFitted(scrolls: true) { _ in
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(PhoneEnergyCopy.howItWorks, colour: IronroadStyle.muted, size: PadPanes.Size.caption)
                Text(EnergyExplainer.howItWorks(policy: home.latestEnergyPolicy, canWrite: canWrite,
                                                publishedPolicy: home.syncStatus.snapshot?.liveWorkoutXPPolicy))
                    .font(IronroadStyle.font(.body, size: isTall ? 20 : PadPanes.Size.body))
                    .lineSpacing(isTall ? 12 : isRoomy && size.height >= 780 ? 11 : 5).foregroundStyle(IronroadStyle.cream)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .padHomeCard(seed: 4_550)
        .accessibilityIdentifier("phone.energy.explanation")
    }
}
