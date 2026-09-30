import IronroadCore
import SwiftUI

/// Inventory's tabs: the bag and, beside it, the pets (spec §Screens,
/// "Tabbed alongside the bag"). The bag stays mounted while Pets shows, so its
/// arrangement and any drag are not rebuilt by switching tabs.
struct PhoneBagTabs<Bag: View>: View {
    enum Tab: String, CaseIterable, Identifiable {
        case bag = "BAG", pets = "PETS", log = "LOG"
        var id: Self { self }
    }

    @ObservedObject var pets: PhonePetStore
    // [ASSUMPTION] The item log (`it-collection-log`) has no design-doc home
    // of its own; this bag tab strip, where every other "what do I own"
    // surface already lives, is the least surprising place.
    @ObservedObject var itemLog: PhoneItemLogStore
    @ViewBuilder let bag: Bag
    @State private var tab = Tab.bag

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(Tab.allCases) { item in
                    Button { tab = item } label: {
                        Text(item.rawValue).font(IronroadStyle.gameFont(size: 17))
                            .foregroundStyle(tab == item ? IronroadStyle.figure : IronroadStyle.muted)
                            .frame(maxWidth: .infinity, minHeight: 32)
                            .background(tab == item ? IronroadStyle.phoneSelectedTile.opacity(0.55) : Color.black.opacity(0.2),
                                        in: RoundedRectangle(cornerRadius: 4))
                            .overlay { RoundedRectangle(cornerRadius: 4).stroke(IronroadStyle.phoneBronze.opacity(0.7), lineWidth: 1) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(tab == item ? .isSelected : [])
                    .accessibilityIdentifier("phone.inventory.tab.\(item.rawValue.lowercased())")
                }
            }
            ZStack {
                bag.opacity(tab == .bag ? 1 : 0).allowsHitTesting(tab == .bag).accessibilityHidden(tab != .bag)
                if tab == .pets { PhonePetsScreen(store: pets) }
                if tab == .log { PhoneItemLogScreen(store: itemLog) }
            }
        }
    }
}

struct PhonePetsScreen: View {
    @ObservedObject var store: PhonePetStore
    @State private var detail: PetCollection.Card?

    var body: some View {
        Group {
            if let collection = store.collection {
                ScrollView {
                    VStack(spacing: 10) {
                        summary(collection)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                            ForEach(collection.cards) { card in
                                Button { if card.owned { detail = card } } label: { PhonePetCard(card: card) }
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
                            Text(message).font(.system(size: 12)).foregroundStyle(IronroadStyle.cream)
                        }
                        // Pets are meant to be their own creatures (spec
                        // §Screens); until each is drawn, say so on screen.
                        Text("Placeholder art: each pet shows its skill's icon until it is drawn.")
                            .font(.system(size: 11)).foregroundStyle(IronroadStyle.muted)
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier("phone.pets.placeholder-note")
                    }
                    .padding(.bottom, 12)
                }
                .scrollIndicators(.hidden)
                .refreshable { await store.refresh() }
            } else {
                emptyState
            }
        }
        .task { await store.refresh() }
        .sheet(item: $detail) { card in
            PhonePetDetail(card: card, isActive: store.collection?.active == card.skill,
                           makeActive: { store.makeActive(card.skill) }, stopShowing: { store.makeActive(nil) })
                .presentationDetents([.medium])
        }
        .accessibilityIdentifier("phone.pets.screen")
    }

    private func summary(_ collection: PetCollection) -> some View {
        VStack(spacing: 5) {
            Text(collection.collectedText).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
            ProgressView(value: Double(collection.ownedSkills.count), total: Double(collection.cards.count))
                .tint(IronroadStyle.levelUp)
                .accessibilityHidden(true)
            Text(collection.active.map { "Showing \($0.displayName) pet on the Skills screen" }
                 ?? "Tap a pet you have found to show it on the Skills screen.")
                .font(.system(size: 12)).foregroundStyle(IronroadStyle.cream)
                .multilineTextAlignment(.center)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("phone.pets.summary")
    }

    @ViewBuilder private var emptyState: some View {
        VStack(spacing: 10) {
            if !store.isConfigured {
                Text("Connect to your server to see your pets.")
            } else if store.isLoading {
                ProgressView().tint(IronroadStyle.cream)
                Text("Reading your pets…")
            } else {
                Text(store.errorMessage ?? "Your pets couldn't be loaded. Check the connection and try again.")
                Button("Try again") { Task { await store.refresh() } }
                    .font(.headline).frame(minHeight: 44)
            }
        }
        .font(.system(size: 13)).foregroundStyle(IronroadStyle.cream)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("phone.pets.empty")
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
                .font(.system(size: 10)).foregroundStyle(IronroadStyle.cream)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(card.isActive ? "ACTIVE" : card.status ?? "FOUND")
                .font(.system(size: 9, weight: .bold))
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

private struct PhonePetDetail: View {
    let card: PetCollection.Card
    let isActive: Bool
    let makeActive: () -> Void
    let stopShowing: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            PhonePetArt(skill: card.skill, owned: true).frame(width: 110, height: 110)
            Text(card.name).font(IronroadStyle.gameFont(size: 24)).foregroundStyle(IronroadStyle.figure)
            if let date = card.acquiredAt {
                Text("Found \(PhonePetDate.text(date))").font(.system(size: 12)).foregroundStyle(IronroadStyle.muted)
            }
            Button(isActive ? "Stop showing on the Skills screen" : "Show on the Skills screen") {
                if isActive { stopShowing() } else { makeActive() }
                dismiss()
            }
            .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(IronroadStyle.darkLabel)
            .background(IronroadStyle.levelUp, in: RoundedRectangle(cornerRadius: 8))
            .accessibilityIdentifier("phone.pets.detail.toggle")
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(IronroadStyle.background)
        .preferredColorScheme(.dark)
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
