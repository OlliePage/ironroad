import IronroadCore
import SwiftUI
import UIKit

/// The machines nearby, to pick the one the player is at. An app panel: a sheet
/// from the foot on iPhone, a card beside the page's button on iPad. Every state
/// of it has a way on without a machine.
struct MachineListPanel: View {
    let session: MachineSession
    /// Of the card on iPad. Nil for the iPhone's sheet.
    var width: CGFloat?
    let done: () -> Void
    @Environment(\.openURL) private var openURL

    /// Of the card.
    static let height: CGFloat = 470

    private var isCard: Bool { width != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            IronroadStyle.wordsText(MachineCopy.title, size: 30).font(IronroadStyle.gameFont(size: 30)).foregroundStyle(IronroadStyle.figure)
                .padding(.top, isCard ? 18 : 12)
            if session.blockedBy == nil {
                line(MachineCopy.hint(session.wanted), IronroadStyle.muted, id: "train.machines.hint").padding(.top, 4)
            }
            VStack(alignment: .leading, spacing: 10) {
                if let note = session.noteWords { line(note, IronroadStyle.lagging, id: "train.machines.note") }
                content
            }
            .padding(.top, 14)
            .frame(maxWidth: .infinity, minHeight: isCard ? 0 : 200, maxHeight: isCard ? .infinity : nil, alignment: .topLeading)
            Button(MachineCopy.carryOn) {
                session.letGo()
                done()
            }
            .buttonStyle(TrainQuietButtonStyle(height: 54, text: 22))
            .padding(.top, 14)
            .padding(.bottom, isCard ? 18 : 6)
            .accessibilityIdentifier("train.machines.without")
        }
        .padding(.horizontal, isCard ? 18 : 0)
        // Closed once it has answered and is the right sort, and not before: a refusal is said here.
        .onChange(of: session.isRight) { _, isRight in if isRight { done() } }
        .containerIdentifier("train.panel.machines")
    }

    @ViewBuilder
    private var content: some View {
        if let block = session.blockedBy {
            line(MachineCopy.words(block), IronroadStyle.cream, id: "train.machines.blocked")
            if block == .notAllowed {
                Button(MachineCopy.openSettings) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(TrainStartButtonStyle(height: 54, text: 22))
                .accessibilityIdentifier("train.machines.settings")
            }
        } else if session.rows.isEmpty {
            line(session.hasFoundNothing ? MachineCopy.nothingYet(session.wanted) : MachineCopy.looking, IronroadStyle.cream, id: "train.machines.looking")
        } else {
            MachineRows(session: session, rows: session.rows, below: session.hasFoundNothing ? MachineCopy.nothingYet(session.wanted) : nil)
                .frame(maxHeight: isCard ? .infinity : 280)
        }
    }

    private func line(_ words: String, _ colour: Color, id: String) -> some View {
        IronroadStyle.wordsText(words, size: 20).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(colour)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(id)
    }
}

/// Those nearby. A tap joins one.
struct MachineRows: View {
    let session: MachineSession
    let rows: [NearbyMachines.Row]
    /// In the space under them, so that no row moves from under a finger when it comes.
    var below: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(rows) { row($0) }
                if let below {
                    IronroadStyle.wordsText(below, size: 20).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                        .accessibilityIdentifier("train.machines.none-near")
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func row(_ machine: NearbyMachines.Row) -> some View {
        let isPicked = session.isPicking(machine.id), shape = RoundedRectangle(cornerRadius: 10)
        let detail = machine.doubt.map(MachineCopy.words) ?? (machine.isKnown ? MachineCopy.usedBefore : nil)
        return Button { session.pick(machine.id) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    IronroadStyle.wordsText(machine.title, size: 25).font(IronroadStyle.gameFont(size: 25))
                        .foregroundStyle(isPicked ? IronroadStyle.figure : IronroadStyle.cream).lineLimit(1)
                    if let below = isPicked ? MachineCopy.joining : detail {
                        Text(below).font(IronroadStyle.gameFont(size: 20))
                            .foregroundStyle(IronroadStyle.muted)
                    }
                }
                Spacer(minLength: 8)
                if let digits = machine.digits {
                    Text(verbatim: digits).font(IronroadStyle.gameFont(size: 32))
                        .foregroundStyle(isPicked ? IronroadStyle.figure : IronroadStyle.cream).fixedSize()
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 62)
            .background { shape.fill(Color(hex: isPicked ? 0x2B2417 : 0x1C170F)) }
            .overlay { shape.strokeBorder(isPicked ? IronroadStyle.figure : TrainPalette.edge, lineWidth: isPicked ? 2 : 1) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(session.isHeld)
        .accessibilityIdentifier("train.machines.row")
    }
}

/// On the page before START: the machine, or the way to one, and whose metres
/// are on it already.
struct TrainMachineLine: View {
    let session: MachineSession
    /// The sort that this exercise is done on.
    let kind: MachineKind
    let isPad: Bool
    /// The list itself is open over it.
    var isListOpen = false
    let open: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Button(action: open) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) {
                        IronroadStyle.wordsText(title, size: titleSize).font(IronroadStyle.gameFont(size: titleSize))
                            .foregroundStyle(session.isHeld && !session.isJoined ? IronroadStyle.cream : IronroadStyle.figure).lineLimit(1)
                        IronroadStyle.wordsText(detail.words, size: 20).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(detail.colour)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                            .accessibilityIdentifier("train.run.machine.state")
                    }
                    Spacer(minLength: 0)
                    TrainChevron().stroke(session.isHeld ? IronroadStyle.muted : IronroadStyle.figure, lineWidth: 3)
                        .frame(width: 16, height: 8).rotationEffect(.degrees(-90))
                }
                .padding(.horizontal, 14).padding(.vertical, 6)
                .frame(minHeight: session.isHeld ? 58 : 76)
                .background { plate }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("train.run.machine")
            if let offer = session.offer { question(offer) }
        }
    }

    private var titleSize: CGFloat { isPad ? session.isHeld ? 28 : 34 : session.isHeld ? 25 : 30 }

    /// With none joined it is larger and has a gold edge, to be found at a glance (Ollie, 29 December 2026: "eye-catching as a call to action").
    private var plate: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        return shape.fill(Color(hex: 0x1C170F)).overlay {
            shape.strokeBorder(session.isJoined ? IronroadStyle.figure : session.isHeld ? TrainPalette.edge : TrainPalette.gold,
                               lineWidth: session.isHeld ? 1 : 2)
        }
    }

    private var title: String {
        guard session.isHeld else { return MachineCopy.join }
        return [session.picked?.title ?? MachineCopy.joined, session.picked?.digits].compactMap { $0 }.joined(separator: " ")
    }

    private var detail: (words: String, colour: Color) {
        switch session.state {
        case .joining: (MachineCopy.joining, IronroadStyle.cream)
        case .joined: (MachineCopy.joined, IronroadStyle.progress)
        case .reconnecting: (MachineCopy.reconnecting, IronroadStyle.lagging)
        case .idle, .looking, .blocked:
            if let note = session.noteWords {
                (note, IronroadStyle.lagging)
            } else if !isListOpen, let near = session.nearWords {
                (near, IronroadStyle.cream)
            } else {
                (MachineCopy.joinDetail(kind), IronroadStyle.muted)
            }
        }
    }

    /// Nothing on the machine can say whose they are, so the player does.
    private func question(_ offer: MachineFigures) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            IronroadStyle.wordsText(MachineCopy.already(offer.metres), size: 20).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.cream)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("train.run.machine.already")
            HStack(spacing: 0) {
                Button(MachineCopy.fromNothing) { session.say(isOurs: false) }
                    .buttonStyle(TrainPartStyle(isChosen: !session.isOurs, text: 20)).accessibilityIdentifier("train.run.machine.from-nothing")
                Button(MachineCopy.countThem) { session.say(isOurs: true) }
                    .buttonStyle(TrainPartStyle(isChosen: session.isOurs, text: 20)).accessibilityIdentifier("train.run.machine.count")
            }
            .modifier(TrainPartsFrame(height: 46))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
