import IronroadCore
import SwiftUI

/// The Log's Collections: the item collection with the pets below it and, once
/// the world is open, the bestiary below them, on one page. Each section
/// watches only its own store, so one that is missing, reading or failing says
/// so for itself and leaves the others alone (`LogCollectionsPresentation`).
struct PhoneLogCollections: View {
    let itemLog: PhoneItemLogStore?
    let pets: PhonePetStore?
    let open: (PhoneCollectionDetail) -> Void
    @Environment(PhoneBestiaryStore.self) private var bestiary: PhoneBestiaryStore?

    private var sections: [LogCollectionsPresentation.Section] {
        LogCollectionsPresentation.sections(hasItemLog: itemLog != nil, hasPets: pets != nil, hasBestiary: bestiary != nil)
    }

    var body: some View {
        VStack(spacing: 10) {
            ForEach(sections, id: \.self) { section in
                switch section {
                case .items:
                    if let itemLog { PhoneItemLogSection(store: itemLog) { open(.item($0)) } }
                case .pets:
                    if let pets { PhonePetsSection(store: pets) { open(.pet($0)) } }
                case .bestiary:
                    if let bestiary { PhoneBestiarySection(store: bestiary) { open(.creature($0)) } }
                case .missing(let part):
                    PhoneCollectionSection(part: part) {
                        PhoneCollectionNote(note: LogCollectionsPresentation.missingNote(for: part))
                    }
                }
            }
        }
    }
}

struct PhoneCollectionIcon: View {
    let part: LogCollectionsPresentation.Part

    var body: some View {
        switch part {
        case .items: IconAsset(.itemCollection)
        case .pets: IconAsset(.pets)
        case .bestiary: PhoneCreatureArt(isMet: true)
        }
    }
}

/// One framed part of Collections, under its own name.
struct PhoneCollectionSection<Content: View>: View {
    let part: LogCollectionsPresentation.Part
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                PhoneCollectionIcon(part: part).frame(width: 30, height: 30)
                Text(LogCollectionsCopy.title(part).uppercased())
                    .font(IronroadStyle.gameFont(size: 17)).lineLimit(1).foregroundStyle(IronroadStyle.figure)
                Spacer(minLength: 0)
            }
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .modifier(PhonePanelCell())
    }
}

/// Why a section has nothing to show, or nothing newer, with another try
/// where one can help.
struct PhoneCollectionNote: View {
    let note: LogCollectionsPresentation.Note
    var retry: @MainActor () async -> Void = {}

    var body: some View {
        VStack(spacing: 10) {
            if note.isLoading { ProgressView().tint(IronroadStyle.cream) }
            Text(note.text)
                .ironroadText(.body, size: 16).foregroundStyle(IronroadStyle.cream)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if note.offersRetry {
                Button { Task { await retry() } } label: {
                    Text(LogCollectionsCopy.tryAgain)
                        .ironroadText(.link, size: 18).foregroundStyle(IronroadStyle.figure)
                        .frame(minWidth: 88, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// An item, pet or creature the player has opened from Collections.
enum PhoneCollectionDetail {
    case item(ItemLogEntryPayload)
    case pet(PetCollection.Card)
    case creature(BestiaryPresentation.Card)

    var title: String {
        switch self {
        case .item(let entry): entry.name
        case .pet(let card): card.name
        case .creature(let card): card.name
        }
    }
}

extension View {
    /// Shows a found item or pet, or a creature met, inside this panel.
    func collectionDetail(_ detail: Binding<PhoneCollectionDetail?>, pets: PhonePetStore?) -> some View {
        inFrameDetail(item: detail, identifier: "phone.adventure-log.collection.detail", title: \.title) { shown in
            switch shown {
            case .item(let entry):
                PhoneItemLogDetail(entry: entry)
            case .pet(let card):
                PhonePetDetail(card: card, isActive: pets?.collection?.active == card.skill,
                               makeActive: { pets?.makeActive(card.skill) }, stopShowing: { pets?.makeActive(nil) },
                               close: { detail.wrappedValue = nil })
            case .creature(let card):
                ScrollView { PhoneBestiaryDetail(card: card).padding(16) }
                    .scrollIndicators(.hidden)
                    .hidingTopScrollEdgeEffect()
            }
        }
    }
}
