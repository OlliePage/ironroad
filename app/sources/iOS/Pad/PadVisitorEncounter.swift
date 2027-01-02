import IronroadCore
import SwiftUI
import UIKit

/// A visitor's arrival, challenge, result and reward across an iPad's window:
/// the whole painting with the note beside it, or above it when the window is
/// upright. `PhoneRandomEventEncounter` keeps the stage, its movement and its
/// sound; this only arranges them, so a turn moves the same things about.
struct PadVisitorEncounter: View {
    let notice: RandomEventNotice
    let stage: RandomEventPresentationStage
    let artwork: RandomEventArtwork
    /// False until this stage's own movement begins.
    let hasMoved: Bool
    let advance: () -> Void
    let skip: () -> Void
    var referenceDate: Date?

    private var isReward: Bool { !stage.isMeeting && !notice.showsBoard(at: stage) }
    /// A visitor whose painting is still to come has the note alone.
    private var showsPainting: Bool { !isReward && artwork.hasScene }

    private var action: String? {
        stage.isMeeting || isReward ? notice.action(at: stage) : notice.boardAction
    }

    var body: some View {
        GeometryReader { proxy in
            let safe = proxy.safeAreaInsets
            let window = CGSize(width: proxy.size.width + safe.leading + safe.trailing,
                                height: proxy.size.height + safe.top + safe.bottom)
            ZStack(alignment: .topLeading) {
                ground(window, safeTop: safe.top)
                if isReward {
                    reward(window, safeTop: safe.top)
                } else {
                    meeting(window, safe: safe)
                }
            }
            .frame(width: window.width, height: window.height, alignment: .topLeading)
            .ignoresSafeArea()
        }
        .foregroundStyle(IronroadStyle.cream)
    }

    // MARK: What it stands on

    /// The gate, dark enough to read against. Beside a painting it is darkest
    /// at the painting's edge; a note or reward alone stands in a panel.
    private func ground(_ window: CGSize, safeTop: CGFloat) -> some View {
        let panel = VisitorEncounterLayout.panel(window: window, safeTop: safeTop)
        return PadGateBackdrop(isDimmed: false)
            .frame(width: window.width, height: window.height)
            .overlay(alignment: .topLeading) {
                if showsPainting {
                    LinearGradient(colors: [Self.dark.opacity(0.93), Self.brown.opacity(0.86)],
                                   startPoint: .leading, endPoint: .trailing)
                } else {
                    let shape = RoundedRectangle(cornerRadius: PhoneShellOverlayLayout.cornerRadius)
                    shape
                        .fill(EllipticalGradient(stops: [.init(color: Self.dark.opacity(0.94), location: 0.3),
                                                         .init(color: Self.brown.opacity(0.80), location: 1)],
                                                 center: UnitPoint(x: 0.5, y: 0.52), endRadiusFraction: 0.7))
                        .overlay { shape.strokeBorder(PadPanes.outline, lineWidth: PadPanes.outlineWidth) }
                        .frame(width: panel.width, height: panel.height)
                        .offset(x: panel.minX, y: panel.minY)
                }
            }
            .allowsHitTesting(false)
    }

    private static let dark = Color(red: 0.047, green: 0.039, blue: 0.024)
    private static let brown = Color(red: 0.063, green: 0.051, blue: 0.031)

    private var header: some View {
        HStack(spacing: 0) {
            Text("IRONROAD").font(IronroadStyle.gameFont(size: 22))
            Spacer(minLength: 0)
            Button(action: skip) {
                Text("Skip").font(IronroadStyle.gameFont(size: PadPanes.Size.button))
                    .frame(minWidth: 64, minHeight: VisitorEncounterLayout.headerHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padHover()
            .accessibilityIdentifier("event.skip")
        }
        .padding(.leading, 26).padding(.trailing, 14)
    }

    private func button(_ title: String) -> some View {
        Button(title, action: advance)
            .buttonStyle(PadVisitorButtonStyle())
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier(stage.actionIdentifier)
    }

    // MARK: The meeting and the notice

    private func meeting(_ window: CGSize, safe: EdgeInsets) -> some View {
        VisitorArrangement(safeTop: safe.top, safeBottom: safe.bottom) {
            if showsPainting {
                painting(standsBeside: VisitorEncounterLayout.standsBeside(window))
                    .layoutValue(key: VisitorPart.self, value: .painting)
            }
            header.layoutValue(key: VisitorPart.self, value: .header)
            note.layoutValue(key: VisitorPart.self, value: .note)
            if let action {
                button(action).layoutValue(key: VisitorPart.self, value: .button)
            }
        }
    }

    /// The visitor walks in once and takes leave once. In between the same
    /// painting stands, whatever the note beside it says.
    private func painting(standsBeside: Bool) -> some View {
        let isWalkingIn = stage == .arrival || stage == .farewell
        return Color.clear
            .overlay {
                RandomEventRoadScene(artwork: artwork, portrait: false,
                                     farewell: stage == .farewell || notice.isDeparture,
                                     arrived: hasMoved || !isWalkingIn)
            }
            .clipped()
            .overlay(alignment: .trailing) {
                if standsBeside {
                    Rectangle().fill(IronroadStyle.phoneBronze).frame(width: 3)
                } else {
                    Rectangle().strokeBorder(IronroadStyle.phoneBronze, lineWidth: 2)
                }
            }
            .shadow(color: .black.opacity(0.5), radius: standsBeside ? 0 : 7, y: standsBeside ? 0 : 4)
            .allowsHitTesting(false)
    }

    /// The largest setting of the note that is whole in the room there is.
    private var note: some View {
        ViewThatFits(in: .vertical) {
            ForEach(PadVisitorNote.Setting.allCases, id: \.self) { paper($0) }
            ScrollView { paper(.close) }.scrollBounceBehavior(.basedOnSize)
        }
        // Reset the note once per visit. Giving each candidate the same
        // event ID causes ViewThatFits to trap on duplicate child identities.
        .id(notice.eventID)
        .containerIdentifier(notice.showsBoard(at: stage) ? "event.board" : "pad.visitor.note")
    }

    private func paper(_ setting: PadVisitorNote.Setting) -> some View {
        PadVisitorNote(notice: notice, stage: stage, artwork: artwork, setting: setting,
                       stampHasLanded: hasMoved, now: referenceDate ?? Date())
    }

    // MARK: The reward

    private func reward(_ window: CGSize, safeTop: CGFloat) -> some View {
        let panel = VisitorEncounterLayout.panel(window: window, safeTop: safeTop)
        return VStack(spacing: 0) {
            header.padding(.top, 12)
            VStack(spacing: 0) {
                Text(notice.title).font(IronroadStyle.gameFont(size: PadPanes.Size.body))
                    .foregroundStyle(IronroadStyle.muted)
                if stage == .cosmetic {
                    Text(notice.keepsakeHeading).font(IronroadStyle.gameFont(size: PadPanes.Size.button))
                        .foregroundStyle(IronroadStyle.levelUp).padding(.top, 10)
                }
                Text(notice.heading(at: stage)).font(IronroadStyle.gameFont(size: PadPanes.Size.pageTitle))
                    .padding(.top, 10)
                rewardArt(VisitorEncounterLayout.rewardSize(window: window)).padding(.top, 14)
                if stage == .cosmetic {
                    Text(notice.keepsakeKind).font(IronroadStyle.gameFont(size: PadPanes.Size.body))
                        .foregroundStyle(IronroadStyle.muted).padding(.top, 6)
                }
                if stage == .lamp || stage == .cosmetic {
                    Text(notice.destination(at: stage)).font(IronroadStyle.gameFont(size: PadPanes.Size.button))
                        .accessibilityIdentifier("event.reward-in-bag").padding(.top, 6)
                } else {
                    Text(RandomEventNotice.rewardWaits).font(IronroadStyle.gameFont(size: PadPanes.Size.button))
                        .padding(.top, 6)
                }
                button(notice.action(at: stage))
                    .frame(maxWidth: VisitorEncounterLayout.widestButton)
                    .padding(.top, 24)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            // As far from the foot as the header is tall, so it stands in the middle of the panel.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, window.height < 800 ? 14 : 44)
        }
        .frame(width: panel.width, height: panel.height)
        .offset(x: panel.minX, y: panel.minY)
    }

    /// The picture gives way before the words or the button do.
    private func rewardArt(_ size: CGFloat) -> some View {
        Color.clear
            .overlay {
                GeometryReader { box in
                    let side = min(size, box.size.height)
                    ZStack {
                        if stage == .lamp || stage == .cosmetic {
                            EllipticalGradient(colors: [IronroadStyle.levelUp.opacity(0.30), .clear])
                                .frame(width: side * 1.4, height: side * 1.1)
                            Group {
                                if stage == .lamp {
                                    Image(artwork.lamp(for: notice.lampGrade)).resizable().scaledToFit()
                                } else {
                                    ItemArtwork(itemID: notice.cosmeticItemID)
                                }
                            }
                            .frame(width: side, height: side)
                            .offset(y: hasMoved ? 0 : side / 15).opacity(hasMoved ? 1 : 0)
                        } else {
                            RoadwardenCasketRig(isOpen: stage == .opening && hasMoved)
                                .frame(width: side, height: side)
                        }
                    }
                    .frame(width: box.size.width, height: box.size.height)
                }
            }
            .frame(minHeight: 120, maxHeight: size)
            .allowsHitTesting(false)
    }
}

/// Which part of the window a view is, for the arrangement to place.
private struct VisitorPart: LayoutValueKey {
    enum Part { case painting, header, note, button }
    static let defaultValue = Part.note
}

private struct VisitorArrangement: Layout {
    let safeTop: CGFloat
    let safeBottom: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        func layout(noteHeight: CGFloat?) -> VisitorEncounterLayout {
            .make(window: bounds.size, safeTop: safeTop, safeBottom: safeBottom,
                  hasPainting: subviews.contains { $0[VisitorPart.self] == .painting },
                  hasButton: subviews.contains { $0[VisitorPart.self] == .button }, noteHeight: noteHeight)
        }
        // The note is asked for the room there is, then everything stands round its answer.
        let asked = layout(noteHeight: nil)
        let room = ProposedViewSize(width: asked.note.width, height: asked.noteRoom)
        let note = subviews.first { $0[VisitorPart.self] == .note }?.sizeThatFits(room)
        let settled = layout(noteHeight: note?.height)
        for view in subviews {
            let part = view[VisitorPart.self]
            let frame: CGRect
            switch part {
            case .painting: frame = settled.painting ?? .zero
            case .header: frame = settled.header
            case .note: frame = settled.note
            case .button: frame = settled.button
            }
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: part == .note ? room : ProposedViewSize(frame.size))
        }
    }
}

/// The parchment pinned up beside the visitor, in one of a few settings: a
/// short window has smaller pictures and the stamp beside the name.
private struct PadVisitorNote: View {
    enum Setting: CaseIterable { case open, snug, tight, close }

    let notice: RandomEventNotice
    let stage: RandomEventPresentationStage
    let artwork: RandomEventArtwork
    let setting: Setting
    let stampHasLanded: Bool
    let now: Date

    private var isRoomy: Bool { setting == .open }
    /// The pictures beside their words rather than above them.
    private var isClose: Bool { setting == .close }

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, isRoomy ? 40 : 34)
            .padding(.top, isRoomy ? 40 : 28)
            .padding(.bottom, isRoomy ? 34 : 24)
            .foregroundStyle(IronroadStyle.darkLabel)
            .background { ParchmentPaper(artwork: artwork, showsEdges: true) }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay {
                RoundedRectangle(cornerRadius: 4).strokeBorder(IronroadStyle.phoneBronze.opacity(0.85), lineWidth: 2)
            }
            .shadow(color: .black.opacity(0.45), radius: 6, y: 4)
            .overlay(alignment: .topLeading) { pin }
            .overlay(alignment: .topTrailing) { pin }
    }

    @ViewBuilder private var content: some View {
        if let rival = notice.rook {
            RookVisitPaper(notice: notice, rival: rival, stage: stage, now: now)
        } else if notice.isDeparture {
            VStack(alignment: .leading, spacing: isRoomy ? 24 : 16) {
                name
                RandomEventFailure(notice: notice, isPad: true)
                line(notice.visitor.failureLine, size: isRoomy ? 27 : 22)
                line(notice.visitor.farewellLine, size: isRoomy ? 27 : 22)
            }
        } else if notice.showsBoard(at: stage) {
            board
        } else if stage == .challenge {
            challenge
        } else {
            words(notice.words(at: stage), parting: notice.parting(at: stage))
        }
    }

    private func words(_ said: String, parting: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: isRoomy ? 24 : 16) {
            name
            rule
            line(said, size: isRoomy ? 27 : 22)
            if let parting { line(parting, size: PadPanes.Size.body, ink: ParchmentInk.secondaryText) }
        }
    }

    private var challenge: some View {
        VStack(alignment: .leading, spacing: isRoomy ? 24 : isClose ? 14 : 18) {
            name
            line(notice.challenge, size: isRoomy ? 27 : 24)
            line(notice.familyLabel, size: PadPanes.Size.body, ink: ParchmentInk.secondaryText)
            rule
            prizes(picture: setting == .open ? 200 : setting == .snug ? 160 : 124)
            rule
            line(notice.remaining(at: now), size: PadPanes.Size.body)
        }
    }

    private var board: some View {
        let isStamped = stage == .stamp && notice.verified
        let stampsAbove = setting == .open || setting == .snug
        return VStack(alignment: .leading, spacing: isRoomy ? 22 : isClose ? 12 : 15) {
            if isStamped, stampsAbove {
                stamp(size: isRoomy ? 40 : 34)
                    .frame(maxWidth: .infinity).padding(.vertical, 4)
            }
            name.frame(maxWidth: .infinity, alignment: .leading).overlay(alignment: .trailing) {
                if isStamped, !stampsAbove { stamp(size: 30).fixedSize() }
            }
            line(notice.visitor.arrivalLine, size: isRoomy ? 22 : 20)
            rule
            line(notice.familyLabel, size: PadPanes.Size.body, ink: ParchmentInk.secondaryText)
            HStack(alignment: .top, spacing: 12) {
                // The tick is drawn 18 points across, so it is enlarged whole.
                RandomEventChallengeTick(isComplete: notice.verified)
                    .frame(width: 18, height: 18).scaleEffect(28 / 18).frame(width: 28, height: 28)
                line(notice.challenge, size: isRoomy ? 30 : 26).frame(minHeight: 28)
            }
            VStack(alignment: .leading, spacing: 8) {
                if notice.showsProgress {
                    if notice.visitorID == .roadwarden {
                        line(RandomEventPresentationCopy.bestOuting, size: PadPanes.Size.small,
                             ink: ParchmentInk.secondaryText)
                    }
                    line(notice.challengeProgress.label, size: isRoomy ? 36 : 32)
                }
                RandomEventHouseProgressBar(fraction: notice.barFraction, height: 14)
            }
            line(notice.status(at: now), size: PadPanes.Size.body)
                .accessibilityIdentifier("event.proof-status")
            rule
            prizes(picture: setting == .open ? 146 : 108)
        }
    }

    private var name: some View { line(notice.title, size: isRoomy ? 36 : 34) }

    /// It comes down with the spring the iPhone's has.
    private func stamp(size: CGFloat) -> some View {
        RandomEventCompleteStamp(hasLanded: stampHasLanded, size: size, border: isRoomy ? 4 : 3)
            .animation(.spring(duration: 0.4, bounce: 0.12), value: stampHasLanded)
            .allowsHitTesting(false)
    }

    private func prizes(picture: CGFloat) -> some View {
        // A keepsake still to be painted has a plain mark, which is no picture to enlarge.
        let isPainted = ItemArtworkAsset.name(for: notice.cosmeticItemID) { UIImage(named: $0) != nil } != nil
        return HStack(alignment: .bottom, spacing: 16) {
            prize(notice.lampName, RandomEventPresentationCopy.guaranteedReward, picture: picture) {
                Image(artwork.lamp(for: notice.lampGrade)).resizable().scaledToFit()
            }
            prize(notice.cosmeticName, notice.keepsakeLine, picture: picture) {
                let side = isPainted ? picture : min(picture, 96)
                ItemArtwork(itemID: notice.cosmeticItemID).frame(width: side, height: side)
            }
        }
    }

    @ViewBuilder private func prize(_ name: String, _ kind: String, picture: CGFloat,
                                    @ViewBuilder art: () -> some View) -> some View {
        if isClose {
            HStack(spacing: 10) {
                art().frame(width: 76, height: 76)
                VStack(alignment: .leading, spacing: 5) {
                    line(name, size: PadPanes.Size.body)
                    line(kind, size: PadPanes.Size.caption, ink: ParchmentInk.secondaryText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(spacing: 6) {
                art().frame(width: picture, height: picture)
                line(name, size: isRoomy ? 21 : 19).multilineTextAlignment(.center)
                line(kind, size: PadPanes.Size.small, ink: ParchmentInk.secondaryText)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func line(_ words: String, size: CGFloat, ink: Color = IronroadStyle.darkLabel) -> some View {
        IronroadStyle.numberText(words, size: size).foregroundStyle(ink).lineSpacing(5)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var rule: some View {
        Rectangle().fill(IronroadStyle.phoneBronze.opacity(0.75)).frame(height: 1)
    }

    private var pin: some View {
        Circle().fill(IronroadStyle.phoneBronze).frame(width: 9, height: 9).padding(12)
    }
}

/// The one thing a visitor's page asks for.
private struct PadVisitorButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(IronroadStyle.gameFont(size: 22))
            .foregroundStyle(IronroadStyle.figure)
            .frame(maxWidth: .infinity, minHeight: VisitorEncounterLayout.buttonHeight)
            .stoneSurface(IronroadStyle.phoneSelectedTile, border: Color(red: 0.65, green: 0.49, blue: 0.27),
                          cornerRadius: 4, seed: 9_710)
            .contentShape(Rectangle())
            .brightness(configuration.isPressed ? -0.06 : 0)
            .padHover(cornerRadius: 4)
    }
}
