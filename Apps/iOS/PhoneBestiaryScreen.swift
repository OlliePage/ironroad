import IronroadCore
import SwiftUI

/// The third section of Log > Collections: a place for every creature, then
/// every meeting with a former self and the lands walked so far. A creature
/// never fought is a dark shape that does not open.
struct PhoneBestiarySection: View {
    let store: PhoneBestiaryStore
    let open: (BestiaryPresentation.Card) -> Void

    var body: some View {
        PhoneCollectionSection(part: .bestiary) {
            if let book = store.book {
                VStack(spacing: 5) {
                    Text(book.metText).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
                    ProgressView(value: Double(book.metCount), total: Double(max(book.slots.count, 1)))
                        .tint(IronroadStyle.levelUp)
                }
                .accessibilityIdentifier("phone.bestiary.summary")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(book.slots, id: \.id) { slot in
                        Button { if let card = slot.card { open(card) } } label: { PhoneCreatureCard(slot: slot) }
                            .buttonStyle(.plain)
                            .disabled(slot.card == nil)
                            .accessibilityIdentifier("phone.bestiary.\(slot.id)")
                    }
                }
                .containerIdentifier("phone.bestiary.grid")
                PhoneBestiaryNotes(book: book)
            }
            if let note = LogCollectionsPresentation.note(for: .bestiary, reading: store.reading) {
                PhoneCollectionNote(note: note, retry: store.refresh)
                    .containerIdentifier(store.book == nil ? "phone.bestiary.empty" : "phone.bestiary.message")
            }
        }
        .containerIdentifier("phone.bestiary.screen")
    }
}

/// Stands in for every creature until they are drawn, as it does in the fight.
struct PhoneCreatureArt: View {
    let isMet: Bool

    var body: some View {
        PixelIcon(rows: FightPixelArt.enemySilhouette)
            .grayscale(1)
            .colorMultiply(isMet ? IronroadStyle.muted : .black)
            .opacity(isMet ? 1 : 0.55)
    }
}

private struct PhoneCreatureCard: View {
    let slot: BestiaryPresentation.Slot

    var body: some View {
        let isMet = slot.card != nil
        VStack(spacing: 3) {
            PhoneCreatureArt(isMet: isMet)
                .frame(height: 60)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(IronroadStyle.inset.opacity(0.7), in: RoundedRectangle(cornerRadius: 4))
            Text(slot.card?.name ?? slot.walkedPast ?? "??")
                .font(IronroadStyle.gameFont(size: 14))
                .foregroundStyle(isMet ? IronroadStyle.figure : IronroadStyle.muted)
                .multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 32)
        }
        .padding(6)
        .background(IronroadStyle.phoneRail.opacity(isMet ? 0.95 : 0.6), in: RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(isMet ? IronroadStyle.levelUp : IronroadStyle.subdued, lineWidth: isMet ? 1.5 : 1)
        }
    }
}

/// What stands under the creatures: the score with the former selves met, then
/// each kind of land walked and what it follows. Neither is there before its
/// first, so that nothing says there are any to find.
struct PhoneBestiaryNotes: View {
    let book: BestiaryPresentation

    var body: some View {
        if !book.formerSelves.isEmpty {
            part(BestiaryPresentation.formerSelvesTitle) {
                ForEach(Array(book.formerSelves.enumerated()), id: \.offset) { _, line in
                    IronroadStyle.wordsText(line, size: 15).foregroundStyle(IronroadStyle.cream)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .containerIdentifier("phone.bestiary.former-selves")
        }
        if !book.lands.isEmpty {
            part(BestiaryPresentation.landsTitle) {
                ForEach(book.lands) { land in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(land.name).font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.cream)
                        IronroadStyle.wordsText(land.line, size: 15).foregroundStyle(IronroadStyle.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .containerIdentifier("phone.bestiary.lands")
        }
    }

    private func part(_ title: String, @ViewBuilder lines: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.figure)
            lines()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }
}

/// A creature that has been met, under the name the panel gives it: what has
/// been learned, and "?" for the rest.
struct PhoneBestiaryDetail: View {
    let card: BestiaryPresentation.Card

    var body: some View {
        VStack(spacing: 14) {
            PhoneCreatureArt(isMet: true).frame(width: 80, height: 112)
            VStack(spacing: 4) {
                Text(card.typeLine).font(IronroadStyle.gameFont(size: 16))
                    .foregroundStyle(card.isBoss ? IronroadStyle.levelUp : IronroadStyle.cream)
                IronroadStyle.wordsText(card.traitLine, size: 14).foregroundStyle(IronroadStyle.muted)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            facts(card.stats)
            if let maxHit = card.maxHit { line(maxHit) }
            facts(card.record)
            if let progress = card.progress { line(progress) }
            moves
            drops
        }
        .frame(maxWidth: .infinity)
        .containerIdentifier("phone.bestiary.detail")
    }

    private var moves: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading(BestiaryPresentation.movesTitle)
            ForEach(Array(card.moves.enumerated()), id: \.offset) { _, move in
                VStack(alignment: .leading, spacing: 3) {
                    Text(move.name).font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.cream)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(move.warning.label).font(IronroadStyle.gameFont(size: 14)).foregroundStyle(IronroadStyle.muted)
                        IronroadStyle.wordsText(move.warning.value, size: 15).foregroundStyle(IronroadStyle.cream)
                    }
                    if let maxHit = move.maxHit {
                        IronroadStyle.wordsText(maxHit, size: 14).foregroundStyle(IronroadStyle.muted)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var drops: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading(card.drops.title)
            ForEach(Array(card.drops.rows.enumerated()), id: \.offset) { _, drop in
                HStack(spacing: 10) {
                    ItemArtwork(itemID: drop.itemID, fit: .slot)
                        .colorMultiply(drop.isSeen ? .white : .black)
                        .opacity(drop.isSeen ? 1 : 0.55)
                        .frame(width: 34, height: 34)
                    Text(drop.name).font(IronroadStyle.gameFont(size: 16))
                        .foregroundStyle(drop.isSeen ? IronroadStyle.figure : IronroadStyle.cream)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Group {
                        if let quantity = drop.quantity {
                            Text(quantity).font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.muted)
                        }
                        if let rate = drop.rate {
                            Text(rate).font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.cream)
                                .frame(minWidth: 40, alignment: .trailing)
                        }
                    }
                    .fixedSize()
                }
            }
            if let note = card.drops.note {
                Text(note).font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.muted)
            }
            if let gearNote = card.drops.gearNote {
                IronroadStyle.wordsText(gearNote, size: 14).foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
    }

    private func line(_ text: String) -> some View {
        IronroadStyle.wordsText(text, size: 15).foregroundStyle(IronroadStyle.cream)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func facts(_ facts: [BestiaryPresentation.Fact]) -> some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(facts, id: \.label) { fact in
                VStack(spacing: 2) {
                    IronroadStyle.numberText(fact.value, size: 20).foregroundStyle(IronroadStyle.figure)
                    Text(fact.label).font(IronroadStyle.gameFont(size: 13)).foregroundStyle(IronroadStyle.muted)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 8)
        .background(IronroadStyle.inset.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
    }
}
