import IronroadCore
import SwiftUI

/// Spoils, the knock-out, or the flight, over the stage. The server has
/// already credited every non-coin drop and resolved the pile by the time
/// this shows; the overlay reveals, it does not decide. A former self that has
/// won cheers over what it took.
struct FightEndingView: View {
    let session: FightSession
    let result: FightResultPayload?
    let isSubmitting: Bool
    let failure: String?
    /// What a knock-out cost on the road (`JourneyWalkCopy.wakes`).
    let wakes: String
    /// What the map calls the stop at the end of a leg.
    let place: (Int) -> String
    let retry: () -> Void
    let dismiss: () -> Void
    @Environment(\.celebrationFeedback) private var feedback
    @Environment(\.scenePhase) private var scenePhase
    /// Counts up once, when the former self that won begins to cheer.
    @State private var cheers = 0
    /// The party of a race against a ghost, for whichever of you and your former
    /// self has won. It goes on for as long as this is open.
    @State private var party = GhostPartyFeedback()
    @State private var partyBegan: Date?
    @AppStorage(AppSoundPreferenceStore.enabledKey) private var soundsEnabled = false

    /// An ending the server has recorded that somebody celebrates: a win, or a
    /// loss to a former self, which celebrates its own. Not while submitting,
    /// not after a failure (the retry that succeeds flips this to true once),
    /// and not a demo fight that recorded nothing.
    private var isCelebrated: Bool {
        guard result != nil, !isSubmitting, failure == nil else { return false }
        if case .won? = session.outcome { return true }
        return victor != nil
    }

    /// The former self that has just beaten the player.
    private var victor: FormerSelf? {
        session.outcome == .knockedOut ? session.formerSelf : nil
    }

    var body: some View {
        VStack(spacing: 10) {
            if let victor {
                FormerSelfCheer(former: victor, art: session.species.art, cheers: cheers)
            }
            Text(banner)
                .font(IronroadStyle.gameFont(size: 22))
                .foregroundStyle(bannerTint)
                .multilineTextAlignment(.center)
            if isSubmitting {
                ProgressView().tint(IronroadStyle.cream)
                Text("Recording the fight.")
                    .font(.system(size: 12))
                    .foregroundStyle(IronroadStyle.muted)
            } else if let failure {
                Text(failure)
                    .font(.system(size: 12))
                    .foregroundStyle(IronroadStyle.decayText)
                    .multilineTextAlignment(.center)
                Button(action: retry) {
                    Text("TRY AGAIN")
                        .font(IronroadStyle.gameFont(size: 15))
                        .foregroundStyle(IronroadStyle.levelUp)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .skillTileSurface(colour: IronroadStyle.phoneSelectedTile, seed: 7_900, cornerCut: 7)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.fight.ending.retry")
            } else {
                rows
                BrokenGearPanel(items: result?.broken ?? [], picture: 48, size: 17)
            }
            if result == nil && !isSubmitting && failure == nil {
                Text("Demo. Nothing was recorded.")
                    .font(.system(size: 11))
                    .foregroundStyle(IronroadStyle.subdued)
            }
            Button(action: dismiss) {
                Text("CONTINUE")
                    .font(IronroadStyle.gameFont(size: 15))
                    .foregroundStyle(IronroadStyle.cream)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .skillTileSurface(colour: IronroadStyle.frame, seed: 7_901, cornerCut: 7)
            }
            .buttonStyle(.plain)
            .disabled(isSubmitting)
            .accessibilityIdentifier("phone.fight.ending.continue")
        }
        .padding(14)
        .frame(maxWidth: 320)
        // Behind the words, which stay easy to read.
        .background {
            if let partyBegan, let former = session.formerSelf {
                GhostPartyConfetti(winner: winner, joy: former.joy, began: partyBegan)
            }
        }
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBevelDark, cornerRadius: 6, seed: 7_902, shadow: true)
        .containerIdentifier("phone.fight.ending")
        .onChange(of: isCelebrated, initial: true) { _, isCelebrated in
            guard isCelebrated else { return }
            guard let former = session.formerSelf else { return feedback.celebrate(.medium) }
            if victor != nil { cheers += 1 }
            partyBegan = .now
            party.start(winner, joy: former.joy, sounds: soundsEnabled)
            party.play(.arrive, joy: former.joy)
        }
        .onDisappear { party.stop() }
        .onChange(of: scenePhase) { _, phase in if phase == .background { party.stop() } }
    }

    private var winner: GhostParty.Winner { victor == nil ? .you : .ghost }

    private var banner: String {
        switch session.outcome {
        case .won?: session.formerSelf.map { ending(.won, $0) } ?? "SPOILS"
        case .knockedOut?: victor.map { ending(.lost, $0) } ?? "YOU WERE KNOCKED OUT"
        case .fled?: "YOU FLED"
        case nil: ""
        }
    }

    private func ending(_ ending: FormerSelfRecordPayload.Ending, _ former: FormerSelf) -> String {
        FightCopy.formerSelfEnding(ending, totalLevel: former.totalLevel, totalLevelNow: former.totalLevelNow).uppercased()
    }

    private func margin(_ ending: FormerSelfRecordPayload.Ending, _ former: FormerSelf) -> some View {
        let words = FightCopy.formerSelfMargin(ending, totalLevel: former.totalLevel, totalLevelNow: former.totalLevelNow)
        // Wraps rather than shrinks: a drawn comma keeps its size when the letters shrink.
        return IronroadStyle.numberText(words, size: 26)
            .foregroundStyle(IronroadStyle.cream)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("phone.fight.ending.margin")
    }

    private var bannerTint: Color {
        switch session.outcome {
        case .knockedOut?: IronroadStyle.decayText
        case .fled?: IronroadStyle.cream
        default: IronroadStyle.levelUp
        }
    }

    @ViewBuilder
    private var rows: some View {
        switch session.outcome {
        case .won(let drops)?:
            if let former = session.formerSelf {
                margin(.won, former)
            } else {
                // `drops` is the phone's own raw log. It still names a coins
                // stack (`DropRoll` is unchanged, on purpose) and knows nothing
                // of the armour the server rolled for: see `FightSpoilsProjection`.
                stacks(FightSpoilsProjection.visible(drops, credited: result), empty: "Nothing fell.")
            }
        case .knockedOut?:
            if let victor { margin(.lost, victor) }
            if let result {
                if result.leftOpen == true {
                    IronroadStyle.wordsText(FightCopy.lostByLeaving, size: 14)
                        .foregroundStyle(IronroadStyle.decayText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("phone.fight.ending.left-open")
                }
                Text("KEPT").font(IronroadStyle.gameFont(size: 11)).foregroundStyle(IronroadStyle.header)
                stacks(result.kept, empty: "Nothing.")
                Text("LEFT WHERE YOU FELL").font(IronroadStyle.gameFont(size: 11)).foregroundStyle(IronroadStyle.header)
                stacks(result.dropped, empty: "Nothing.")
                if let lost = result.lostForGood {
                    Text("GONE FOR GOOD").font(IronroadStyle.gameFont(size: 11)).foregroundStyle(IronroadStyle.decayText)
                        .lineLimit(1)
                    stacks(lost, empty: "Nothing.")
                }
                Text(wakes)
                    .font(.system(size: 12))
                    .foregroundStyle(IronroadStyle.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if let leg = result.formerSelfLeg {
                    IronroadStyle.wordsText(FightCopy.formerSelfStandsAgain(at: place(leg)), size: 14)
                        .foregroundStyle(IronroadStyle.cream)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("phone.fight.ending.stands-again")
                }
            }
        case .fled?:
            IronroadStyle.wordsText(
                FightCopy.flightCost(stamina: session.staminaSpentFleeing, used: session.used), size: 14
            )
            .foregroundStyle(IronroadStyle.cream)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("phone.fight.ending.flight-cost")
            Text("\(session.species.name) is where it was.")
                .font(.system(size: 12))
                .foregroundStyle(IronroadStyle.muted)
        case nil:
            EmptyView()
        }
    }

    private func stacks(_ stacks: [ItemStack], empty: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if stacks.isEmpty {
                Text(empty).font(.system(size: 12)).foregroundStyle(IronroadStyle.muted)
            }
            ForEach(stacks, id: \.self) { stack in
                HStack {
                    Text(ItemCatalog.name(of: stack.itemID))
                        .font(IronroadStyle.gameFont(size: 13))
                        .foregroundStyle(IronroadStyle.cream)
                    Spacer()
                    Text("×\(stack.quantity)")
                        .font(IronroadStyle.gameFont(size: 13))
                        .foregroundStyle(IronroadStyle.levelUp)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// The former self that has just won: its weapon goes up, and it cheers at the
/// player. A silhouette has to turn to them first.
private struct FormerSelfCheer: View {
    let former: FormerSelf
    let art: String
    /// A new count sets it off once.
    let cheers: Int

    var body: some View {
        // With a raised weapon there is more of them, so they stand smaller.
        let isDrawn = TravellerLooks(former) != nil
        let height = isDrawn ? 92.0 : 108.0
        let poses = FightSession.StagePose.cheer
        FormerSelfPortrait(former: former, posture: cheers == 0 ? .guarding : .raised, height: height) { silhouette }
            .phaseAnimator(Array(poses.indices), trigger: cheers) { figure, beat in
                figure
                    .scaleEffect(poses[beat].scale, anchor: .bottom)
                    .rotationEffect(.degrees(poses[beat].leanDegrees), anchor: .bottom)
                    .offset(y: -poses[beat].rise * height)
            } animation: { beat in
                poses[beat].rise > 0 ? Animation.easeOut(duration: 0.2) : Animation.easeIn(duration: 0.18)
            }
            // Room for the leaps, so that nothing under it moves.
            .padding(.top, isDrawn ? 56 : 36)
            .accessibilityIdentifier("phone.fight.ending.cheer")
    }

    private var silhouette: some View {
        picture
            .scaleEffect(x: cheers == 0 ? 1 : -1)
            .animation(.easeInOut(duration: 0.25), value: cheers)
    }

    @ViewBuilder
    private var picture: some View {
        if UIImage(named: art) != nil {
            Image(art).resizable().scaledToFit()
        } else {
            PixelIcon(rows: FightPixelArt.enemySilhouette).foregroundStyle(IronroadStyle.levelUp)
        }
    }
}
