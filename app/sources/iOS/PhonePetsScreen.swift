import IronroadCore
import SwiftUI

/// The second section of Log > Collections: a card for every skill's pet, and
/// which one the Skills screen shows.
struct PhonePetsSection: View {
    @ObservedObject var store: PhonePetStore
    let open: (PetCollection.Card) -> Void

    var body: some View {
        PhoneCollectionSection(part: .pets) {
            if let collection = store.collection {
                summary(collection)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(collection.cards) { card in
                        Button { if card.owned { open(card) } } label: { PhonePetCard(card: card) }
                            .buttonStyle(.plain)
                            .disabled(!card.owned)
                            .accessibilityIdentifier("phone.pets.\(card.skill.rawValue)")
                    }
                }
                .containerIdentifier("phone.pets.grid")
            }
            if let note = LogCollectionsPresentation.note(for: .pets, reading: store.reading) {
                PhoneCollectionNote(note: note, retry: store.refresh)
                    .containerIdentifier(store.collection == nil ? "phone.pets.empty" : "phone.pets.message")
            }
        }
        .containerIdentifier("phone.pets.screen")
    }

    private func summary(_ collection: PetCollection) -> some View {
        VStack(spacing: 5) {
            Text(collection.collectedText).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
            ProgressView(value: Double(collection.ownedSkills.count), total: Double(collection.cards.count))
                .tint(IronroadStyle.levelUp)
            Text(collection.activeLine)
                .ironroadText(.body, size: 15).foregroundStyle(IronroadStyle.cream)
                .multilineTextAlignment(.center)
        }
        .accessibilityIdentifier("phone.pets.summary")
    }
}

extension PetCollection {
    var activeLine: String {
        active.map { "Showing \($0.displayName) pet on the Skills screen" }
            ?? "Tap a pet you have found to show it on the Skills screen."
    }
}

extension PetCollection.Card {
    var statusLabel: String { isActive ? "ACTIVE" : status ?? "FOUND" }
}

enum PhonePetDate {
    static func text(_ date: Date) -> String { date.formatted(date: .long, time: .omitted) }
}

/// Placeholder until the pets are drawn: the skill's own icon with the pet
/// glyph, or a dark silhouette of it for a slot not yet found.
struct PhonePetArt: View {
    let skill: Skill
    let owned: Bool
    /// The little pet at the foot of the picture, larger on a larger one.
    var mark: CGFloat = 14

    var body: some View {
        SkillIcon(skill: skill)
            .colorMultiply(owned ? .white : .black)
            .opacity(owned ? 1 : 0.55)
            .overlay(alignment: .bottomTrailing) {
                if owned {
                    PixelIcon(rows: InterfacePixelArt.pet).frame(width: mark, height: mark)
                }
            }
    }
}

struct PhonePetCard: View {
    let card: PetCollection.Card

    var body: some View {
        VStack(spacing: 3) {
            PhonePetArt(skill: card.skill, owned: card.owned)
                .frame(height: 52)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(IronroadStyle.inset.opacity(0.7), in: RoundedRectangle(cornerRadius: 4))
            Text(card.owned ? card.name : "??")
                .font(IronroadStyle.gameFont(size: 14))
                .foregroundStyle(card.owned ? IronroadStyle.figure : IronroadStyle.muted)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(card.skill.displayName)
                .font(IronroadStyle.font(.body, size: 13)).foregroundStyle(IronroadStyle.cream)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(card.statusLabel)
                .font(IronroadStyle.font(.label, size: 12))
                .foregroundStyle(card.owned ? IronroadStyle.darkLabel : IronroadStyle.muted)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(card.owned ? IronroadStyle.levelUp : Color.black.opacity(0.35), in: Capsule())
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(6)
        .frame(maxWidth: .infinity)
        .background(IronroadStyle.phoneRail.opacity(card.owned ? 0.95 : 0.6), in: RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(card.owned ? IronroadStyle.levelUp : IronroadStyle.subdued,
                        lineWidth: card.isActive ? 3 : card.owned ? 1.5 : 1)
        }
    }
}

/// A found pet, under the name the panel gives it.
struct PhonePetDetail: View {
    let card: PetCollection.Card
    let isActive: Bool
    let makeActive: () -> Void
    let stopShowing: () -> Void
    let close: () -> Void
    @Environment(\.logLook) private var look

    static func toggleLabel(isActive: Bool) -> String {
        isActive ? "Stop showing on the Skills screen" : "Show on the Skills screen"
    }

    var body: some View {
        VStack(spacing: look.size(12, 16)) {
            PhonePetArt(skill: card.skill, owned: true, mark: look.size(14, 26))
                .frame(width: look.size(110, 124), height: look.size(110, 124))
            if let date = card.acquiredAt {
                Text("Found \(PhonePetDate.text(date))").ironroadText(.body, size: look.size(15, 17))
                    .foregroundStyle(IronroadStyle.muted)
            }
            Button {
                if isActive { stopShowing() } else { makeActive() }
                close()
            } label: {
                Text(Self.toggleLabel(isActive: isActive))
                    .frame(maxWidth: .infinity, minHeight: look.size(44, 48)).contentShape(Rectangle())
            }
            .ironroadText(.link, size: 18)
            .foregroundStyle(IronroadStyle.darkLabel)
            .background(IronroadStyle.levelUp, in: RoundedRectangle(cornerRadius: 8))
            .padHover(cornerRadius: 8)
            .accessibilityIdentifier("phone.pets.detail.toggle")
        }
        .padding(look.size(20, 0))
    }
}

/// The active pet beside the Skills screen's headline.
struct PhoneActivePetBadge: View {
    let skill: Skill

    var body: some View {
        PhonePetArt(skill: skill, owned: true)
            .frame(width: 28, height: 28)
            .accessibilityIdentifier("phone.skills.active-pet")
    }
}
