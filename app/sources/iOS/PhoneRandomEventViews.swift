import IronroadCore
import SwiftUI
import UIKit

/// Only the page actually in front can acknowledge an update. A board or
/// home card may be mounted off screen, including below the scroll position.
struct VisitorVisibility: Sendable {
    let visit: PhoneRandomEventStore.Update?
    let offer: PhoneRandomEventStore.Update?
    let saw: @MainActor @Sendable (PhoneRandomEventStore.Update) async -> Void
}

extension EnvironmentValues {
    @Entry var visibleVisitor: VisitorVisibility?
}

struct VisitorReceipt: ViewModifier {
    enum Entry { case visit(Int64?), offer(String) }

    let entry: Entry
    var scrolls = false
    @Environment(\.visibleVisitor) private var visible
    @State private var onScreen = false

    private var update: PhoneRandomEventStore.Update? {
        guard !scrolls || onScreen, let visible else { return nil }
        switch entry {
        case .visit(let id):
            switch visible.visit?.kind {
            case .arrival(let current), .reward(let current): return current == id ? visible.visit : nil
            default: return nil
            }
        case .offer(let id): return visible.offer?.kind == .offer(id) ? visible.offer : nil
        }
    }

    func body(content: Content) -> some View {
        Group {
            if scrolls {
                content.onScrollVisibilityChange(threshold: 0.25) { onScreen = $0 }
            } else {
                content
            }
        }
        .task(id: update) { [update, visible] in
            if let update, let visible { await visible.saw(update) }
        }
    }
}

/// The components accept display facts; none can create evidence or grant an item.
struct RandomEventNotice {
    var title: String = RandomEventPresentationCopy.visitor
    var visitorID: RandomEventVisitorID = .roadwarden
    var templateID: RandomEventTemplateID = .distanceOuting
    var targetRepetitions = 0
    var serverProgress: Int?
    var isDeparture = false
    var challenge: String
    var lampGrade: RandomEventLampGrade
    var bestMetres: Int
    var targetMetres: Int
    var checking: Bool
    var verified: Bool
    var cosmeticAwarded: Bool
    var cosmeticAlreadyOwned: Bool
    var departsAt: Date?
    /// False on a device whose reading of Health is off: it has measured nothing, so it must not say "0".
    var measuredHere = true
    /// Only for a distance that was covered too slowly: the quickest time for it, and the time allowed.
    var quickestMinutes: Int?
    var limitMinutes = 0
    var rook: RookVisit?
    var rivalBody: OwnBody?
    var earnedKeepsake: RookKeepsake?
    var reply: (@MainActor (Bool) async -> Bool)?
    var eventID: Int64?
    var artwork: RandomEventArtwork { .init(visitorID: visitorID, rookScene: rook?.scene, rivalBody: rivalBody) }

    var visitor: RandomEventVisitor { RandomEventVisitors.visitor(for: visitorID) }
    /// Judged from this device's own Health, not from the sets the server holds.
    var isJudgedHere: Bool { visitor.path == .deviceHealth }
    var cosmeticItemID: ItemID { earnedKeepsake?.itemID ?? visitor.cosmeticItemID }
    var cosmeticName: String { ItemCatalog.item(cosmeticItemID)?.name ?? "Keepsake" }
    var familyLabel: String {
        switch visitorID {
        case .quarryman: "Strength"
        case .ironbelly: "Core"
        default: visitor.skills.first?.displayName ?? ""
        }
    }
    var challengeProgress: RandomEventChallengeProgress {
        .init(templateID: templateID,
            progress: isDeparture && serverProgress != nil ? serverProgress
                : isJudgedHere ? (measuredHere || bestMetres > 0 ? bestMetres : nil) : serverProgress,
            target: targetMetres, repetitions: targetRepetitions,
            quickestMinutes: quickestMinutes, limitMinutes: limitMinutes)
    }
    var lampName: String {
        switch lampGrade {
        case .lesser: "Lesser lamp"
        case .standard: "Standard lamp"
        case .greater: "Greater lamp"
        case .radiant: "Radiant lamp"
        }
    }
    var progress: RandomEventBoardProgress {
        .init(bestMetres: bestMetres, targetMetres: targetMetres)
    }
    func remaining(at now: Date) -> String {
        RandomEventPresentationCopy.stay(until: departsAt, at: now)
    }

    // What a board says and shows, whichever way round it is laid out.

    func status(at now: Date) -> String {
        verified ? RandomEventPresentationCopy.verified
            : checking ? RandomEventPresentationCopy.checking : remaining(at: now)
    }
    var showsProgress: Bool { !verified || !isJudgedHere || bestMetres > 0 }
    var barFraction: Double { verified ? 1 : challengeProgress.fraction }
    var keepsakeLine: String {
        cosmeticAlreadyOwned ? RandomEventPresentationCopy.keepsakeCollected : RandomEventPresentationCopy.possibleKeepsake
    }
    /// How far a failed challenge got: the server's own figure, so that both devices say the same. Nil where nobody
    /// can tell, and then no figure is shown.
    var failedProgress: String? { serverProgress == nil ? nil : challengeProgress.label }
    /// The rewards as they were fixed on the day of arrival, so a keepsake is named only where it would have been given.
    var lostLine: String {
        RandomEventPresentationCopy.lost([lampName] + (cosmeticAwarded ? [cosmeticName] : []))
    }
    /// The board's one button, when there is something to go on to.
    var boardAction: String? { isDeparture ? "Return" : verified ? "Continue" : nil }
}

extension RandomEventNotice {
    init(event: RandomEventPayload, bestMetres: Int, checking: Bool, isDeparture: Bool, measuredHere: Bool = true,
         quickestMinutes: Int? = nil, rivalBody: OwnBody? = nil, answer: (@MainActor (Bool) async -> Bool)? = nil) {
        let visitor = RandomEventVisitors.visitor(for: event.visitorID)
        self.init(title: event.rook?.name ?? visitor.name, visitorID: event.visitorID, templateID: event.templateID,
            targetRepetitions: event.params.reps, serverProgress: event.progress, isDeparture: isDeparture,
            challenge: event.conditionText, lampGrade: event.lampGrade,
            bestMetres: bestMetres, targetMetres: event.params.target, checking: checking,
            verified: event.completedAt != nil && !(event.rewardWorkoutID?.isEmpty ?? true) && !event.reward.isEmpty,
            cosmeticAwarded: event.visitorID == .rook ? event.earnedRookKeepsake != nil
                : event.reward.contains { $0.itemID == visitor.cosmeticItemID.rawValue },
            cosmeticAlreadyOwned: event.cosmeticAlreadyOwned, departsAt: event.departsAt, measuredHere: measuredHere,
            quickestMinutes: quickestMinutes, limitMinutes: event.params.limitMinutes,
            rook: event.rook, rivalBody: event.rook == nil ? nil : rivalBody,
            earnedKeepsake: event.earnedRookKeepsake, reply: answer, eventID: event.id)
    }
}

/// What an encounter says at each stage, whichever way round it is laid out.
extension RandomEventNotice {
    var keepsakeHeading: String { earnedKeepsake == nil ? "A rare keepsake" : "New keepsake" }
    var keepsakeKind: String { earnedKeepsake?.benefit ?? "Cosmetic" }
    func destination(at stage: RandomEventPresentationStage) -> String {
        stage == .cosmetic && earnedKeepsake != nil ? "Added to your collection" : RandomEventPresentationCopy.bag
    }
    static let rewardWaits = "Your reward awaits."

    func heading(at stage: RandomEventPresentationStage) -> String {
        switch stage {
        case .lamp: lampName
        case .cosmetic: cosmeticName
        case .casket, .opening: "A promise kept"
        default: title
        }
    }

    func words(at stage: RandomEventPresentationStage) -> String {
        switch stage {
        case .challenge: challenge
        case .farewell: isDeparture ? visitor.farewellLine : "The road is yours."
        default: visitorID == .roadwarden ? RandomEventPresentationCopy.greeting : visitor.arrivalLine
        }
    }

    /// Under the last words of a visit that was met. A visitor who was never met just leaves.
    func parting(at stage: RandomEventPresentationStage) -> String? {
        stage == .farewell && !isDeparture ? "Until our paths cross again." : nil
    }

    func action(at stage: RandomEventPresentationStage) -> String {
        stage == .casket ? "Open casket" : stage == .farewell ? "Return" : "Continue"
    }

    /// The notice itself, rather than a meeting or a reward: always while the
    /// proof is not in, so nothing is shown as won before it is.
    func showsBoard(at stage: RandomEventPresentationStage) -> Bool {
        stage == .stamp || stage == .board || (!verified && !stage.isMeeting)
            || (stage == .cosmetic && !cosmeticAwarded)
    }
}

extension RandomEventPresentationStage {
    /// The visitor is standing there.
    var isMeeting: Bool { [.arrival, .challenge, .farewell].contains(self) }
    var actionIdentifier: String { self == .casket ? "event.open-casket" : "event.continue" }
}

struct RandomEventArtwork {
    var visitorID: RandomEventVisitorID = .roadwarden
    var rookScene: RookVisit.Scene?
    var rivalBody: OwnBody?
    var backdropSlot: String {
        switch visitorID {
        case .rook: rookScene?.artworkName ?? ""
        case .roadwarden: "RoadwardenRoad"
        case .floatingLlama: "VisitorFloatingLlamaBackdrop"
        case .stoker: "VisitorStokerBackdrop"
        case .quarryman: "VisitorQuarrymanBackdrop"
        case .ironbelly: "VisitorIronbellyBackdrop"
        case .willow: "VisitorWillowBackdrop"
        }
    }
    var hasScene: Bool { visitorID == .roadwarden || (!backdropSlot.isEmpty && UIImage(named: backdropSlot) != nil) }
    var road = "RoadwardenRoad"
    var foreground = "RoadwardenRoadForeground"
    var character = "RoadwardenCharacter"
    var farewell = "RoadwardenFarewell"
    func lamp(for grade: RandomEventLampGrade) -> String {
        switch grade {
        case .lesser: "RoadwardenLampLesser"
        case .standard: "RoadwardenLampStandard"
        case .greater: "RoadwardenLampGreater"
        case .radiant: "RoadwardenLampRadiant"
        }
    }
    var cosmetic = "RoadwardenBoots"
    var parchment = "RoadwardenParchment"
}

/// Shared by the live interruption and the isolated visual walkthrough.
struct PhoneRandomEventArrivalBanner: View {
    var visitorName = RandomEventPresentationCopy.visitor
    @Environment(\.shellLayout) private var layout
    private var isPad: Bool { layout.style == .pad }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(RandomEventPresentationCopy.arrival).font(IronroadStyle.font(.body, size: isPad ? 20 : nil))
            Text(visitorName).font(IronroadStyle.font(.label, size: isPad ? PadPanes.Size.small : nil))
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(IronroadStyle.darkLabel).background(IronroadStyle.cream)
            // On the paper alone, or the words cast one as well.
            .background { if isPad { IronroadStyle.cream.shadow(color: .black.opacity(0.6), radius: 11, y: 8) } }
            .overlay(Rectangle().stroke(IronroadStyle.phoneBronze, lineWidth: 2))
            .padding(isPad ? 0 : 16).accessibilityIdentifier("event.arrival-banner")
    }
}

struct PhoneRandomEventBoard: View {
    var notice: RandomEventNotice?
    var stage: RandomEventPresentationStage = .board
    var artwork = RandomEventArtwork()
    var continueAction: () -> Void
    var referenceDate: Date? = nil
    /// It came down before this board was drawn, in the iPad's own layout.
    var stampHasLanded = false
    var record = RandomEventRecordPage()
    @Environment(\.smithRoute) private var smithRoute
    @Environment(\.scenePhase) private var scenePhase
    @State private var stampLanded = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                SmithVisitorCard(home: false)
                if let notice {
                    RandomEventRoadScene(artwork: artwork, portrait: true)
                        .frame(height: artwork.hasScene ? (stage == .stamp ? 120 : 230) : 24)
                    if let rival = notice.rook {
                        EventParchment(artwork: artwork) {
                            RookVisitPaper(notice: notice, rival: rival, stage: .board, now: referenceDate ?? Date())
                                .id(notice.eventID)
                                .modifier(VisitorReceipt(entry: .visit(notice.eventID), scrolls: true))
                        }
                    } else if notice.isDeparture {
                        EventParchment(artwork: artwork) {
                            Text(notice.title).font(IronroadStyle.font(.title))
                            RandomEventFailure(notice: notice)
                            Text(notice.visitor.failureLine).font(IronroadStyle.font(.body))
                            Text(notice.visitor.farewellLine).font(IronroadStyle.font(.body))
                        }
                    } else {
                        noticePaper(notice)
                            .modifier(VisitorReceipt(entry: .visit(notice.eventID), scrolls: true))
                    }
                } else if smithRoute == nil {
                    EventParchment(artwork: artwork) {
                        Text(RandomEventPresentationCopy.quiet).font(IronroadStyle.font(.title))
                        Text(RandomEventPresentationCopy.quietDetail).font(IronroadStyle.font(.body))
                    }
                    .padding(16)
                    Image(artwork.road).resizable().scaledToFill()
                        .frame(height: 230).clipped()
                    Text(RandomEventPresentationCopy.nothingToHurry)
                        .font(IronroadStyle.font(.body)).foregroundStyle(IronroadStyle.cream)
                        .padding(20)
                }
                if !record.isEmpty, stage != .stamp {
                    EventParchment(artwork: artwork) { RandomEventRecordList(record: record) }.padding(16)
                }
            }
            .background(Color(red: 0.25, green: 0.20, blue: 0.13))
            .overlay(Rectangle().stroke(IronroadStyle.phoneBronze, lineWidth: 3))
            .padding(16)
        }
        .background(IronroadStyle.background)
        .safeAreaInset(edge: .bottom) {
            if let title = notice?.boardAction {
                EventAction(title: title, identifier: "event.continue", action: continueAction)
                    .padding(.horizontal, 16).padding(.bottom, 8)
                    .background(IronroadStyle.background)
            }
        }
        .containerIdentifier(notice == nil && smithRoute == nil ? "event.quiet" : "event.board")
        .task(id: stage) {
            guard stage == .stamp else { stampLanded = false; return }
            guard scenePhase == .active, !stampHasLanded else { stampLanded = true; return }
            withAnimation(.spring(duration: 0.4, bounce: 0.12)) { stampLanded = true }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { stampLanded = true }
        }
    }

    private func noticePaper(_ notice: RandomEventNotice) -> some View {
        EventParchment(artwork: artwork) {
            if stage == .stamp, notice.verified {
                // Keep the stamp above the fold and in its own space. It must
                // be visible before Continue on a short phone.
                HStack {
                    Spacer(minLength: 0)
                    RandomEventCompleteStamp(hasLanded: stampLanded)
                    Spacer(minLength: 0)
                }.padding(.vertical, 16).allowsHitTesting(false)
            }
            Text(notice.title).font(IronroadStyle.font(.title))
            Text(notice.visitor.arrivalLine).font(IronroadStyle.font(.body))
            Text(notice.familyLabel).font(IronroadStyle.font(.label))
            HStack(alignment: .top, spacing: 10) {
                RandomEventChallengeTick(isComplete: notice.verified).frame(width: 18, height: 18)
                Text(notice.challenge).font(IronroadStyle.font(.body))
                    .fixedSize(horizontal: false, vertical: true)
            }.padding(.vertical, 8)
            VStack(alignment: .leading, spacing: 8) {
                if notice.showsProgress {
                    if notice.visitorID == .roadwarden {
                        Text(RandomEventPresentationCopy.bestOuting).font(IronroadStyle.font(.label))
                    }
                    Text(notice.challengeProgress.label).font(IronroadStyle.font(.number))
                        .contentTransition(.numericText())
                }
                RandomEventHouseProgressBar(fraction: notice.barFraction)
            }
            .animation(.easeOut(duration: 0.5), value: notice.challengeProgress.fraction)
            Text(notice.status(at: referenceDate ?? Date()))
                .font(IronroadStyle.font(.label))
                .accessibilityIdentifier("event.proof-status")
            Divider().overlay(IronroadStyle.phoneBronze)
            rewardRow(image: artwork.lamp(for: notice.lampGrade) + "Icon", title: notice.lampName,
                      subtitle: RandomEventPresentationCopy.guaranteedReward)
            HStack(spacing: 12) {
                ItemArtwork(itemID: notice.cosmeticItemID).frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text(notice.cosmeticName).font(IronroadStyle.font(.body))
                    Text(notice.keepsakeLine)
                        .font(IronroadStyle.font(.label))
                }
            }

        }
    }

    private func rewardRow(image: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(image).resizable().scaledToFit().frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(IronroadStyle.font(.body))
                Text(subtitle).font(IronroadStyle.font(.label))
            }
        }
    }
}

/// One account's frozen free visit, shared by both layouts and by the
/// encounter and permanent board. The server supplies every score shown.
struct RookVisitPaper: View {
    let notice: RandomEventNotice
    let rival: RookVisit
    let stage: RandomEventPresentationStage
    let now: Date
    @State private var sending = false
    @State private var unconfirmed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 12) {
                if !notice.artwork.hasScene { RookPortrait(size: 56) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(rival.name).font(IronroadStyle.font(.title))
                    Text(rival.visitTerms).font(IronroadStyle.font(.label))
                }
            }
            Divider().overlay(IronroadStyle.phoneBronze)
            Text(rival.title).font(IronroadStyle.font(.title))
            if notice.isDeparture {
                Text(RandomEventPresentationCopy.failed).foregroundStyle(ParchmentInk.struckRed)
                Text(notice.challenge)
                score
                Text(RandomEventPresentationCopy.missedLamp(notice.lampGrade))
                Text(rival.farewellLine)
            } else if stage == .farewell {
                Text(rival.winLine)
            } else if stage == .arrival {
                Text(rival.quote)
            } else {
                if notice.verified {
                    Text("You won").foregroundStyle(ParchmentInk.doneGreen)
                } else if stage != .challenge {
                    Text(rival.quote)
                }
                Text(notice.challenge)
                if !rival.needsReply {
                    score
                    if !notice.verified, let retry = rival.retryLine { Text(retry) }
                }
                Text(notice.status(at: now))
                    .font(IronroadStyle.font(.label))
                    .accessibilityIdentifier("event.proof-status")
                Divider().overlay(IronroadStyle.phoneBronze)
                HStack(spacing: 12) {
                    Image(notice.artwork.lamp(for: notice.lampGrade) + "Icon")
                        .resizable().scaledToFit().frame(width: 48, height: 48)
                    Text(notice.lampName)
                }
                if let keepsake = notice.earnedKeepsake {
                    HStack(spacing: 12) {
                        ItemArtwork(itemID: keepsake.itemID).frame(width: 48, height: 48)
                        Text(notice.cosmeticName)
                    }
                }
                if rival.needsReply {
                    if stage == .challenge {
                        Text("Choose your reply on the board before you start.")
                    } else {
                        replies
                    }
                }
            }
        }
        .font(IronroadStyle.font(.body))
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var score: some View {
        Text(rival.resultLine)
        if !rival.rounds.isEmpty { Text(rival.name + " · Weight, reps, roll and match XP").font(IronroadStyle.font(.label)) }
        ForEach(Array(rival.roundLines.enumerated()), id: \.offset) { _, line in
            Text(line).font(IronroadStyle.font(.number))
        }
    }

    @ViewBuilder private var replies: some View {
        Text("Choose before you start. Your reply is final.")
        EventAction(title: "You missed a page · Rematch", identifier: "event.rook.rematch") { send(false) }
            .disabled(sending)
        Text(rival.stretchText)
        HStack(spacing: 10) {
            Image(notice.artwork.lamp(for: notice.lampGrade.next) + "Icon")
                .resizable().scaledToFit().frame(width: 48, height: 48)
            Text(ItemCatalog.name(of: notice.lampGrade.next.itemID))
        }
        EventAction(title: "Put it in ink · Stretch", identifier: "event.rook.stretch") { send(true) }
            .disabled(sending)
        if sending { Text("Checking your reply…") }
        if unconfirmed { Text("Reply unconfirmed. Check your connection and try the same reply again.") }
    }

    private func send(_ stretch: Bool) {
        guard !sending, let answer = notice.reply else { return }
        sending = true
        unconfirmed = false
        Task {
            unconfirmed = !(await answer(stretch))
            sending = false
        }
    }
}

/// A visit that ended unmet, said plainly above the visitor's last words.
struct RandomEventFailure: View {
    let notice: RandomEventNotice
    var isPad = false
    var body: some View {
        VStack(alignment: .leading, spacing: isPad ? 14 : 10) {
            Text(RandomEventPresentationCopy.failed)
                .font(IronroadStyle.font(.title, size: isPad ? 30 : nil)).foregroundStyle(ParchmentInk.struckRed)
            Text(notice.challenge).font(IronroadStyle.font(.body, size: isPad ? 22 : nil))
            if let reached = notice.failedProgress {
                Text(reached).font(IronroadStyle.font(.number, size: isPad ? 22 : nil))
                RandomEventHouseProgressBar(fraction: notice.barFraction)
            }
            Text(notice.lostLine).font(IronroadStyle.font(.body, size: isPad ? 22 : nil))
            Divider().overlay(IronroadStyle.phoneBronze)
        }
        .fixedSize(horizontal: false, vertical: true)
        .containerIdentifier("event.failed")
    }
}

/// Every visit that has ended, under the visitors' board: how often each
/// visitor's challenge was met, then the visits themselves, newest first.
struct RandomEventRecordList: View {
    let record: RandomEventRecordPage
    var isPad = false

    var body: some View {
        VStack(alignment: .leading, spacing: isPad ? 12 : 10) {
            Text(RandomEventPresentationCopy.recordHeading).font(IronroadStyle.font(.title, size: isPad ? 30 : nil))
            ForEach(record.tallies) { tally in
                pair(tally.name, tally.words)
            }
            Divider().overlay(IronroadStyle.phoneBronze)
            ForEach(record.visits) { visit in
                VStack(alignment: .leading, spacing: 3) {
                    pair(visit.name, visit.mark, ink: visit.isMet ? ParchmentInk.doneGreen : ParchmentInk.struckRed)
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        if let howFar = visit.howFar { Text(howFar) }
                        Spacer(minLength: 0)
                        Text(visit.endedAt.formatted(.dateTime.day().month(.abbreviated).year()))
                    }
                    .font(IronroadStyle.font(.label, size: isPad ? PadPanes.Size.small : nil))
                    .foregroundStyle(ParchmentInk.secondaryText)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .containerIdentifier("event.record")
    }

    private func pair(_ name: String, _ value: String, ink: Color = IronroadStyle.darkLabel) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(name)
            Spacer(minLength: 0)
            Text(value).foregroundStyle(ink)
        }
        .font(IronroadStyle.font(.body, size: isPad ? 20 : nil))
    }
}

struct PhoneRandomEventEncounter: View {
    var notice: RandomEventNotice
    var stage: RandomEventPresentationStage
    var artwork = RandomEventArtwork()
    var advance: () -> Void
    var skip: () -> Void
    var referenceDate: Date? = nil
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.celebrationFeedback) private var feedback
    @Environment(\.shellLayout) private var shellLayout
    @State private var moved = false
    @State private var animatedStage: RandomEventPresentationStage?
    /// Measured here, because the shell behind this is not told of a turn.
    @State private var measuredStyle: ShellLayout.Style?

    private var style: ShellLayout.Style { measuredStyle ?? shellLayout.style }
    private var isScene: Bool { stage.isMeeting }

    /// The stage, its movement and its sound are held out here, so none of them
    /// plays again when the window changes shape.
    var body: some View {
        ZStack {
            if style == .pad {
                PadVisitorEncounter(notice: notice, stage: stage, artwork: artwork,
                    hasMoved: moved && animatedStage == stage, advance: advance, skip: skip,
                    referenceDate: referenceDate)
            } else {
                narrow
            }
        }
        .foregroundStyle(IronroadStyle.cream)
        .containerIdentifier("event.\(stage.rawValue)")
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            measuredStyle = ShellLayout.style(shellWidth: width - 2 * ShellLayout.outerMargin, previous: style)
        }
        .task(id: "\(stage.rawValue):\(scenePhase)") {
            guard scenePhase == .active, animatedStage != stage else { return }
            animatedStage = stage
            celebrateRewardStage()
            moved = false
            withAnimation(.easeOut(duration: stage == .opening ? 0.7 : 0.65)) { moved = true }
            // Readable stages remain until the player continues. Automatic motion
            // never runs an off-screen state transition after backgrounding.
        }
        .onChange(of: scenePhase) { _, phase in
            // Finish decorative motion in place. No timers or state advances
            // survive backgrounding and returning never replays the entrance.
            if phase != .active { moved = true }
        }
    }

    private var narrow: some View {
        VStack(spacing: 0) {
            HStack {
                Text("IRONROAD").font(IronroadStyle.font(.label))
                Spacer()
                Button(action: skip) { Text("Skip").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
                    .accessibilityIdentifier("event.skip")
            }.foregroundStyle(IronroadStyle.cream).padding(.horizontal, 20)
            if notice.showsBoard(at: stage) {
                PhoneRandomEventBoard(notice: notice, stage: stage, artwork: artwork,
                    continueAction: advance, referenceDate: referenceDate,
                    stampHasLanded: animatedStage == .stamp)
            } else {
                ScrollView {
                    VStack(spacing: 18) {
                        if isScene {
                            if artwork.hasScene {
                                RandomEventRoadScene(artwork: artwork, portrait: false,
                                                    farewell: stage == .farewell, arrived: moved)
                                    // Lower over a failed challenge, so that all its words are in view.
                                    .containerRelativeFrame(.vertical) { height, _ in
                                        min(notice.isDeparture ? 250 : 350, max(180, height * 0.57))
                                    }
                            }
                            EventParchment(artwork: artwork) {
                                if let rival = notice.rook {
                                    RookVisitPaper(notice: notice, rival: rival, stage: stage, now: referenceDate ?? Date())
                                } else {
                                    heading
                                    if notice.isDeparture, stage == .farewell {
                                        RandomEventFailure(notice: notice)
                                        Text(notice.visitor.failureLine).font(IronroadStyle.font(.body))
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Text(notice.words(at: stage)).font(IronroadStyle.font(.body)).fixedSize(horizontal: false, vertical: true)
                                    if stage == .challenge {
                                        Text(notice.familyLabel).font(IronroadStyle.font(.label))
                                        Text(notice.lampName).font(IronroadStyle.font(.body))
                                        Text(notice.cosmeticAlreadyOwned ? RandomEventPresentationCopy.keepsakeCollected : notice.cosmeticName + " — possible")
                                            .font(IronroadStyle.font(.label))
                                        Text(notice.remaining(at: referenceDate ?? Date())).font(IronroadStyle.font(.label))
                                    }
                                    if let parting = notice.parting(at: stage) { Text(parting).font(IronroadStyle.font(.label)) }
                                }
                            }
                        } else {
                            Text(notice.title).font(IronroadStyle.font(.label))
                                .foregroundStyle(IronroadStyle.muted)
                            if stage == .cosmetic {
                                Text(notice.keepsakeHeading).font(IronroadStyle.font(.body)).foregroundStyle(IronroadStyle.levelUp)
                            }
                            heading.foregroundStyle(IronroadStyle.cream)
                            rewardStage.frame(height: 300)
                            if stage == .lamp || stage == .cosmetic {
                                if stage == .cosmetic { Text(notice.keepsakeKind).font(IronroadStyle.font(.label)) }
                                Text(notice.destination(at: stage)).font(IronroadStyle.font(.body))
                                    .accessibilityIdentifier("event.reward-in-bag")
                            } else {
                                Text(RandomEventNotice.rewardWaits).font(IronroadStyle.font(.body))
                            }
                        }
                    }.padding(.horizontal, 20).padding(.bottom, 20)
                }
                EventAction(title: notice.action(at: stage), identifier: stage.actionIdentifier, action: advance)
                    .padding(.horizontal, 20).padding(.bottom, 12)
            }
        }
        .background(IronroadStyle.background)
    }

    /// Once per stage per encounter (`animatedStage` guards the caller), and
    /// only for a verified notice: an unverified one shows the board, not
    /// the reward.
    private func celebrateRewardStage() {
        guard notice.verified else { return }
        switch stage {
        case .opening:
            feedback.celebrate(.medium)
        case .lamp:
            if let grade = LampGrade(itemID: notice.lampGrade.itemID) {
                feedback.celebrate(CelebrationSize.forLamp(grade))
            }
        default:
            break
        }
    }

    private var heading: some View {
        Text(notice.heading(at: stage)).font(IronroadStyle.font(.title))
            .fixedSize(horizontal: false, vertical: true)
    }
    @ViewBuilder private var rewardStage: some View {
        if stage == .lamp || stage == .cosmetic {
            ZStack {
                Ellipse().fill(RadialGradient(
                    colors: [IronroadStyle.levelUp.opacity(0.28), .clear],
                    center: .center, startRadius: 4, endRadius: 145))
                    .frame(width: 280, height: 220)
                Group {
                    if stage == .lamp {
                        Image(artwork.lamp(for: notice.lampGrade)).resizable().scaledToFit()
                    } else {
                        ItemArtwork(itemID: notice.cosmeticItemID)
                    }
                }.padding(12).offset(y: moved ? 0 : 20).opacity(moved ? 1 : 0)
            }
        } else {
            RoadwardenCasketRig(isOpen: stage == .opening && moved)
        }
    }
}

struct RandomEventRoadScene: View {
    var artwork: RandomEventArtwork
    var portrait: Bool
    var farewell = false
    var arrived = true
    /// Off for the empty road between visits.
    var showsVisitor = true
    /// Off while the painting is out of sight, so that nothing is drawn for nobody.
    var isMoving = true
    private var entering: Bool { !portrait && !arrived }
    var body: some View {
        if artwork.visitorID == .roadwarden {
            GeometryReader { geometry in
                ZStack(alignment: .top) {
                    // Four render planes share one composition: distant plate,
                    // near road, traveller, then motes. Entrance-only offsets keep
                    // the horizon steady once the visitor has arrived.
                    Image(artwork.road).resizable().scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .scaleEffect(1.02).offset(x: entering ? -2 : 0)
                    Image(artwork.foreground).resizable().scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .scaleEffect(1.04).offset(x: entering ? 3 : 0, y: entering ? 1 : 0)
                    LinearGradient(colors: [.black.opacity(0.08), .clear, .black.opacity(0.20)],
                                   startPoint: .top, endPoint: .bottom)
                    if showsVisitor {
                        RoadwardenCharacterRig(farewell: farewell, animated: arrived && !portrait && isMoving)
                            .aspectRatio(2.0 / 3.0, contentMode: .fit)
                            .frame(height: portrait ? geometry.size.height * 1.85 : geometry.size.height * 0.98)
                            .offset(x: arrived ? 0 : 12, y: portrait ? 0 : 4)
                            .opacity(arrived ? 1 : 0)
                    }
                    // Board portraits stay still; inactive scenes are paused by
                    // the particle component.
                    RoadwardenMotes(still: portrait || !isMoving)
                }.frame(width: geometry.size.width, height: geometry.size.height, alignment: .top).clipped()
            }
        } else if artwork.visitorID == .rook, let scene = artwork.rookScene, artwork.hasScene {
            RookStoryScene(moment: .visit(scene), rival: artwork.rivalBody, showsVisitor: showsVisitor)
        } else if artwork.hasScene {
            // Held by its top edge: a wide or tall place cuts the road, never the visitor's head.
            Color.clear.overlay(alignment: .top) {
                Image(artwork.backdropSlot).resizable().scaledToFill()
            }.clipped()
        } else {
            IronroadStyle.background
        }
    }
}

private struct EventParchment<Content: View>: View {
    let artwork: RandomEventArtwork
    let content: Content
    init(artwork: RandomEventArtwork, @ViewBuilder content: () -> Content) {
        self.artwork = artwork
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .frame(maxWidth: .infinity, alignment: .leading).padding(24)
            .foregroundStyle(IronroadStyle.darkLabel)
            .background { ParchmentPaper(artwork: artwork).clipped() }
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3)
                .stroke(IronroadStyle.phoneBronze.opacity(0.8), lineWidth: 2))
            .shadow(color: .black.opacity(0.28), radius: 5, y: 3)
            .overlay(alignment: .topLeading) { pin.padding(8) }
            .overlay(alignment: .topTrailing) { pin.padding(8) }
    }
    private var pin: some View {
        Circle().fill(IronroadStyle.phoneBronze).frame(width: 5, height: 5)
    }
}

/// The paper itself, under a notice or a diary's page.
struct ParchmentPaper: View {
    var artwork = RandomEventArtwork()
    /// Keeps the sheet's worn edges in view at any shape, instead of filling and cropping.
    var showsEdges = false

    var body: some View {
        ZStack {
            IronroadStyle.cream
            if showsEdges {
                Image(artwork.parchment).resizable().opacity(0.62)
            } else {
                Image(artwork.parchment).resizable().scaledToFill().opacity(0.62)
            }
            // Keep the ink clear against the parchment grain.
            Color(red: 0.94, green: 0.87, blue: 0.70).opacity(0.38)
        }
    }
}

/// "COMPLETE", stamped at a tilt over a verified notice.
struct RandomEventCompleteStamp: View {
    var hasLanded: Bool
    var size: CGFloat = 30
    var border: CGFloat = 3
    private let ink = Color(red: 0.12, green: 0.28, blue: 0.18)

    var body: some View {
        Text(RandomEventPresentationCopy.complete).font(IronroadStyle.gameFont(size: size))
            .accessibilityIdentifier("event.complete-stamp")
            .tracking(2).foregroundStyle(ink)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(ink, lineWidth: border))
            .rotationEffect(.degrees(-5))
            .scaleEffect(hasLanded ? 1 : 1.12)
            .opacity(hasLanded ? 1 : 0)
    }
}

struct RandomEventChallengeTick: View {
    var isComplete: Bool
    var body: some View {
        ZStack {
            Rectangle().stroke(IronroadStyle.phoneBronze, lineWidth: 1.5)
            if isComplete {
                Path { path in
                    path.move(to: CGPoint(x: 3, y: 9))
                    path.addLine(to: CGPoint(x: 7, y: 13))
                    path.addLine(to: CGPoint(x: 15, y: 4))
                }.stroke(Color(red: 0.20, green: 0.34, blue: 0.24), style: StrokeStyle(lineWidth: 2.5, lineCap: .square))
            }
        }
    }
}

struct RandomEventHouseProgressBar: View {
    var fraction: Double
    var height: CGFloat = 9
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 1.5).fill(IronroadStyle.diaryBarEmpty)
                RoundedRectangle(cornerRadius: 1.5).fill(Color(red: 0.20, green: 0.34, blue: 0.24))
                    .frame(width: max(0, geometry.size.width) * min(1, max(0, fraction)))
            }.overlay(RoundedRectangle(cornerRadius: 1.5).stroke(IronroadStyle.diaryBarEmptyBorder, lineWidth: 0.75))
        }.frame(height: height)
    }
}

/// The reveal's full-width bronze action; shared with the diary reward
/// chest screen, which reuses this reveal's layout.
struct EventAction: View {
    var title: String
    var identifier: String
    var size: CGFloat? = nil
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(IronroadStyle.font(.body, size: size)).frame(maxWidth: .infinity, minHeight: 48)
                .padding(.vertical, 4).foregroundStyle(IronroadStyle.cream)
                .background(Color(red: 0.32, green: 0.25, blue: 0.14))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(IronroadStyle.phoneBronze, lineWidth: 2))
        }.buttonStyle(.plain).accessibilityIdentifier(identifier)
    }
}

extension UIApplication {
    /// Permission sheets and unrelated UIKit presentations defer automatic arrival.
    @MainActor var eventHasSystemPresentation: Bool {
        connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            .filter(\.isKeyWindow).contains { $0.rootViewController?.presentedViewController != nil }
    }
}
