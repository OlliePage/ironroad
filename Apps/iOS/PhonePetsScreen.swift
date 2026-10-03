import IronroadCore
import SwiftUI

/// The second section of Log > Collections (audit 3 Oct 2026, F45), below
/// the item collection, inside the Log's own scrolling list and
/// pull-to-refresh. A found pet opens in the panel (`InFrameDetail`)
/// through `open`.
struct PhonePetsSection: View {
    @ObservedObject var store: PhonePetStore
    let open: (PetCollection.Card) -> Void

    var body: some View {
        VStack(spacing: 10) {
            PhoneCollectionHeading(title: "Pets")
            if let collection = store.collection {
                summary(collection)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(collection.cards) { card in
                        Button { if card.owned { open(card) } } label: { PhonePetCard(card: card) }
                            .buttonStyle(.plain)
                            .disabled(!card.owned)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(card.accessibilityLabel(foundOn: card.acquiredAt.map(PhonePetDate.text)))
                            .accessibilityHint(card.owned ? "Opens this pet" : "")
                            .accessibilityIdentifier("phone.pets.\(card.skill.rawValue)")
                    }
                }
                .accessibilityIdentifier("phone.pets.grid")
                if let message = store.errorMessage {
                    PhoneCollectionNote(text: message)
                }
                // Pets are meant to be their own creatures (spec
                // §Screens); until each is drawn, say so on screen.
                Text("Placeholder art: each pet shows its skill's icon until it is drawn.")
                    .font(IronroadStyle.gameFont(size: 12)).foregroundStyle(IronroadStyle.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("phone.pets.placeholder-note")
            } else {
                emptyState
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.pets.section")
    }

    private func summary(_ collection: PetCollection) -> some View {
        VStack(spacing: 5) {
            Text(collection.collectedText).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
            ProgressView(value: Double(collection.ownedSkills.count), total: Double(collection.cards.count))
                .tint(IronroadStyle.levelUp)
                .accessibilityHidden(true)
            Text(collection.active.map { "Showing \($0.displayName) pet on the Skills screen" }
                 ?? "Tap a pet you have found to show it on the Skills screen.")
                .font(IronroadStyle.gameFont(size: 14)).foregroundStyle(IronroadStyle.cream)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("phone.pets.summary")
    }

    @ViewBuilder private var emptyState: some View {
        if !store.isConfigured {
            PhoneCollectionNote(text: "Connect to your server to see your pets.")
        } else if store.isLoading {
            PhoneCollectionNote(text: "Reading your pets…")
        } else {
            PhoneCollectionNote(
                text: store.errorMessage ?? "Your pets couldn't be loaded. Check the connection and try again.",
                actionTitle: "Try again"
            ) { Task { await store.refresh() } }
        }
    }
}

enum PhonePetDate {
    static func text(_ date: Date) -> String { date.formatted(date: .long, time: .omitted) }
}

/// Placeholder until the pets are drawn: the skill's own icon with the pet
/// glyph, or a dark silhouette of it for a slot not yet found.
struct PhonePetArt: View {
    let skill: Skill
    let owned: Bool

    var body: some View {
        SkillIcon(skill: skill)
            .colorMultiply(owned ? .white : .black)
            .opacity(owned ? 1 : 0.55)
            .overlay(alignment: .bottomTrailing) {
                if owned {
                    PixelIcon(rows: InterfacePixelArt.pet).frame(width: 14, height: 14)
                }
            }
            .accessibilityHidden(true)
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
            Text(card.isActive ? "ACTIVE" : card.status ?? "FOUND")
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

/// A found pet, opened inside the panel; `InFrameDetail` carries its name
/// as the title and the panel's Back control. Choosing to show or stop
/// showing it returns to the collection.
struct PhonePetDetail: View {
    let card: PetCollection.Card
    let isActive: Bool
    let makeActive: () -> Void
    let stopShowing: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            PhonePetArt(skill: card.skill, owned: true).frame(width: 110, height: 110)
            if let date = card.acquiredAt {
                Text("Found \(PhonePetDate.text(date))")
                    .font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.cream)
            }
            Button {
                if isActive { stopShowing() } else { makeActive() }
                close()
            } label: {
                Text(isActive ? "Stop showing on the Skills screen" : "Show on the Skills screen")
                    .font(IronroadStyle.gameFont(size: 16))
                    .foregroundStyle(IronroadStyle.darkLabel)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(IronroadStyle.levelUp, in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("phone.pets.detail.toggle")
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }
}

/// The active pet beside the Skills screen's headline.
struct PhoneActivePetBadge: View {
    let skill: Skill

    var body: some View {
        PhonePetArt(skill: skill, owned: true)
            .frame(width: 28, height: 28)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Active pet, \(skill.displayName) pet")
            .accessibilityIdentifier("phone.skills.active-pet")
    }
}
