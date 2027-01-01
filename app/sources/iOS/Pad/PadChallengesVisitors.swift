import IronroadCore
import SwiftUI

/// The visitors' board on iPad: the whole painting with the notice beside it,
/// or above it on an upright page. Between visits the road is empty.
struct PadVisitorsBoard: View {
    let notice: RandomEventNotice?
    let stage: RandomEventPresentationStage
    let isActive: Bool
    let continueVisit: () -> Void
    var record = RandomEventRecordPage()
    @State private var stampLanded = false
    @Environment(\.smithRoute) private var smithRoute

    private static let padding: CGFloat = 16
    private static let gap: CGFloat = 22
    /// The paintings are 1,024 pixels across; wider than this they turn soft.
    private static let widestPainting: CGFloat = 690

    private var artwork: RandomEventArtwork {
        notice?.artwork ?? RandomEventArtwork()
    }

    var body: some View {
        GeometryReader { board in
            let room = CGSize(width: max(0, board.size.width - 2 * Self.padding),
                              height: max(0, board.size.height - 2 * Self.padding))
            VStack(spacing: 0) {
                SmithVisitorCard(home: false, isPad: true)
                if notice != nil || smithRoute == nil {
                    GeometryReader { remaining in
                        arrangement(in: remaining.size)
                            .modifier(VisitorReceipt(entry: .visit(notice?.eventID)))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else if !record.isEmpty {
                    ScrollView { RandomEventRecordList(record: record, isPad: true) }
                }
            }
                .frame(width: room.width, height: room.height)
                .padding(Self.padding)
        }
        .stoneSurface(Color(red: 0.25, green: 0.20, blue: 0.13), border: IronroadStyle.phoneBronze,
                      cornerRadius: 6, seed: 3_440)
        .overlay {
            RoundedRectangle(cornerRadius: 6).strokeBorder(IronroadStyle.phoneBronze, lineWidth: 3)
                .allowsHitTesting(false)
        }
        .containerIdentifier(notice == nil && smithRoute == nil ? "event.quiet" : "event.board")
        .task(id: stage) {
            guard stage == .stamp else { stampLanded = false; return }
            guard isActive else { stampLanded = true; return }
            withAnimation(.spring(duration: 0.4, bounce: 0.12)) { stampLanded = true }
        }
    }

    @ViewBuilder private func arrangement(in room: CGSize) -> some View {
        let isShort = room.height < 600
        if !artwork.hasScene {
            words(widest: 640, picture: 200, spread: isShort ? 0 : 50, isShort: isShort)
        } else if room.width > room.height {
            let width = notice == nil ? min(Self.widestPainting, room.width * 0.6)
                : min(room.height * 2 / 3, room.width * 0.55)
            HStack(alignment: notice == nil ? .center : .top, spacing: Self.gap) {
                painting.frame(width: width, height: room.height)
                words(widest: notice == nil ? 450 : 600, picture: 230, spread: 36, isShort: isShort)
            }
        } else {
            VStack(spacing: 18) {
                // A long record scrolls, and leaves the road its third of the page.
                let hasRecord = notice == nil && !record.isEmpty
                painting
                    .frame(minHeight: hasRecord ? max(200, room.height * 0.34) : 200,
                           maxHeight: notice == nil ? room.height * 0.68 : room.height * 0.5)
                words(widest: Self.widestPainting, picture: 130, spread: 0, isShort: false)
                    .fixedSize(horizontal: false, vertical: notice == nil && !hasRecord)
                    .layoutPriority(1)
            }
            .frame(maxWidth: Self.widestPainting)
        }
    }

    private var painting: some View {
        RandomEventRoadScene(artwork: artwork, portrait: false, farewell: notice?.isDeparture == true,
                             showsVisitor: notice != nil, isMoving: isActive)
            .overlay { Rectangle().strokeBorder(IronroadStyle.phoneBronze, lineWidth: 2) }
            .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
    }

    /// The paper and what stands under it. The button never scrolls away.
    /// `spread` is how much further apart the paper's three parts may stand
    /// where there is height to spare.
    @ViewBuilder private func words(widest: CGFloat, picture: CGFloat, spread: CGFloat, isShort: Bool) -> some View {
        VStack(spacing: 14) {
            if let notice {
                if let rival = notice.rook {
                    PadNoticePaper(isShort: isShort) {
                        ScrollView {
                            RookVisitPaper(notice: notice, rival: rival, stage: .board, now: Date())
                                .id(notice.eventID)
                        }
                    }
                } else if notice.isDeparture {
                    PadNoticePaper {
                        ViewThatFits(in: .vertical) {
                            departure(notice)
                            ScrollView { departure(notice) }
                        }
                    }
                } else {
                    PadNoticePaper(isShort: isShort) {
                        ViewThatFits(in: .vertical) {
                            visit(notice, picture: picture, spread: spread, isShort: isShort)
                            ScrollView { visit(notice, picture: 84, spread: 0, isShort: isShort) }
                                .contentMargins(.bottom, 0, for: .scrollContent)
                        }
                    }
                }
                if let title = notice.boardAction {
                    EventAction(title: title, identifier: "event.continue", size: PadPanes.Size.button,
                                action: continueVisit)
                        .padHover(cornerRadius: 3)
                        .frame(maxWidth: 420)
                }
            } else {
                PadNoticePaper { quiet }
                if record.isEmpty {
                    Text(RandomEventPresentationCopy.nothingToHurry)
                        .font(IronroadStyle.gameFont(size: 21)).foregroundStyle(IronroadStyle.cream)
                        .padding(.top, 14)
                } else {
                    PadNoticePaper(isShort: true) {
                        ViewThatFits(in: .vertical) {
                            RandomEventRecordList(record: record, isPad: true)
                            ScrollView { RandomEventRecordList(record: record, isPad: true) }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: widest)
        .frame(maxWidth: .infinity)
    }

    private var quiet: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(RandomEventPresentationCopy.quiet).font(IronroadStyle.gameFont(size: 40))
            Text(RandomEventPresentationCopy.quietDetail).font(IronroadStyle.gameFont(size: 24)).lineSpacing(8)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 44)
        .padding(.horizontal, 6)
    }

    private func departure(_ notice: RandomEventNotice) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(notice.title).font(IronroadStyle.gameFont(size: 36))
            RandomEventFailure(notice: notice, isPad: true)
            Text(notice.visitor.failureLine).font(IronroadStyle.gameFont(size: 22)).lineSpacing(6)
            Text(notice.visitor.farewellLine).font(IronroadStyle.gameFont(size: 22)).lineSpacing(6)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 26)
    }

    private func visit(_ notice: RandomEventNotice, picture: CGFloat, spread: CGFloat, isShort: Bool) -> some View {
        let rule = rule(spread: spread, isShort: isShort)
        let isStamped = stage == .stamp && notice.verified
        return VStack(alignment: .leading, spacing: 0) {
            if isStamped, !isShort {
                RandomEventCompleteStamp(hasLanded: stampLanded, size: 40, border: 4)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10).padding(.bottom, 26)
                    .allowsHitTesting(false)
            }
            Text(notice.title).font(IronroadStyle.gameFont(size: 36))
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .trailing) {
                    // Beside the name on a short page, or the rewards leave it.
                    if isStamped, isShort {
                        RandomEventCompleteStamp(hasLanded: stampLanded, size: 32, border: 3)
                            .fixedSize()
                            .padding(.trailing, 6)
                            .allowsHitTesting(false)
                    }
                }
            line(notice.visitor.arrivalLine, size: 22).padding(.top, 14)
            rule
            line(notice.familyLabel, size: PadPanes.Size.body, ink: ParchmentInk.secondaryText)
            HStack(alignment: .top, spacing: 13) {
                RandomEventChallengeTick(isComplete: notice.verified)
                    .frame(width: 18, height: 18).scaleEffect(28 / 18).frame(width: 28, height: 28)
                line(notice.challenge, size: 30).frame(minHeight: 28)
            }
            .padding(.vertical, isShort ? 14 : 18)
            VStack(alignment: .leading, spacing: 8) {
                if notice.showsProgress {
                    if notice.visitorID == .roadwarden {
                        line(RandomEventPresentationCopy.bestOuting, size: 16, ink: ParchmentInk.secondaryText)
                    }
                    IronroadStyle.numberText(notice.challengeProgress.label, size: 36)
                        .contentTransition(.numericText())
                }
                RandomEventHouseProgressBar(fraction: notice.barFraction, height: 14).padding(.top, 4)
            }
            .animation(.easeOut(duration: 0.5), value: notice.challengeProgress.fraction)
            line(notice.status(at: Date()), size: PadPanes.Size.body)
                .accessibilityIdentifier("event.proof-status")
                .padding(.top, 16)
            if let tally = record.tallies.first(where: { $0.visitorID == notice.visitorID }) {
                line(tally.line, size: PadPanes.Size.body).padding(.top, 6)
            }
            rule
            HStack(alignment: .bottom, spacing: 12) {
                prize(notice.lampName, RandomEventPresentationCopy.guaranteedReward, picture: picture) {
                    Image(artwork.lamp(for: notice.lampGrade)).resizable().scaledToFit()
                }
                // A keepsake still to be painted has a plain mark, which is no picture to enlarge.
                let isPainted = ItemArtworkAsset.name(for: notice.cosmeticItemID) { UIImage(named: $0) != nil } != nil
                prize(notice.cosmeticName, notice.keepsakeLine, picture: picture) {
                    ItemArtwork(itemID: notice.cosmeticItemID)
                        .frame(maxWidth: isPainted ? .infinity : 96, maxHeight: isPainted ? .infinity : 96)
                        .frame(maxHeight: .infinity)
                }
            }
            .layoutPriority(1)
        }
    }

    /// The two lines across the paper take up what the words leave over.
    private func rule(spread: CGFloat, isShort: Bool) -> some View {
        let least: CGFloat = isShort ? 15 : 22
        return VStack(spacing: 0) {
            Spacer(minLength: least)
            Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.75)).frame(height: 1)
            Spacer(minLength: least)
        }
        .frame(maxHeight: 2 * (least + spread) + 1)
    }

    private func line(_ words: String, size: CGFloat, ink: Color = IronroadStyle.darkLabel) -> some View {
        IronroadStyle.numberText(words, size: size).foregroundStyle(ink).lineSpacing(5)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func prize(_ name: String, _ note: String, picture: CGFloat,
                       @ViewBuilder art: () -> some View) -> some View {
        VStack(spacing: 8) {
            art()
                .frame(maxWidth: picture, minHeight: 84, idealHeight: 84, maxHeight: picture)
            line(name, size: 21).multilineTextAlignment(.center)
            line(note, size: 16, ink: ParchmentInk.secondaryText).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

/// The parchment a notice is pinned up on.
private struct PadNoticePaper<Content: View>: View {
    var isShort = false
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 36).padding(.top, isShort ? 24 : 34).padding(.bottom, isShort ? 18 : 26)
            .foregroundStyle(IronroadStyle.darkLabel)
            .background { ParchmentPaper(showsEdges: true) }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay {
                RoundedRectangle(cornerRadius: 4).strokeBorder(IronroadStyle.phoneBronze.opacity(0.85), lineWidth: 2)
            }
            .shadow(color: .black.opacity(0.28), radius: 5, y: 3)
            .overlay(alignment: .topLeading) { pin }
            .overlay(alignment: .topTrailing) { pin }
    }

    private var pin: some View {
        Circle().fill(IronroadStyle.phoneBronze).frame(width: 9, height: 9).padding(12)
    }
}
