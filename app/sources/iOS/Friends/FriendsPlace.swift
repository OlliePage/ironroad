import Observation
import SwiftUI

/// Kept across an iPad resize. Human IDs are offsets in one answer, so a
/// refreshed row must still describe the same person before it can be opened.
@MainActor @Observable
final class FriendsPlace {
    private var selected: Int?
    private var previous: FriendsPresentation.Row?
    private var namesakes = false
    var hasPutOffName = false

    func choose(_ id: Int?, in friends: FriendsPresentation? = nil) {
        selected = id
        previous = friends?.rows.first { $0.id == id }
        namesakes = previous.map { friends?.hasNamesake($0) == true } ?? false
    }

    func player(in friends: FriendsPresentation) -> FriendsPresentation.Row? {
        guard let row = friends.rows.first(where: { $0.id == selected }) else { return nil }
        guard let previous, !row.isYou, !row.isRival else { return row }
        guard previous.name == row.name else { return nil }
        if namesakes || friends.hasNamesake(row) {
            guard namesakes == friends.hasNamesake(row), previous == row else { return nil }
        }
        return row
    }

    func reconcile(_ friends: FriendsPresentation?) {
        guard let friends else { return choose(nil) }
        choose(player(in: friends)?.id, in: friends)
    }

    func clear() {
        choose(nil)
        hasPutOffName = false
    }

    func asksName(_ friends: FriendsPresentation) -> Bool { friends.name == nil && !hasPutOffName }
}

private extension FriendsPresentation {
    func hasNamesake(_ row: Row) -> Bool {
        rows.contains { !$0.isYou && !$0.isRival && $0.id != row.id && $0.name == row.name }
    }
}

struct FriendsPage: View {
    let store: FriendsStore
    let place: FriendsPlace
    let isPad: Bool
    let isInFront: Bool

    var body: some View {
        let order = isInFront ? store.friends.flatMap { place.asksName($0) ? nil : $0.order } : nil
        Group {
            if isPad {
                PadFriendsPage(store: store, place: place, isOpen: isInFront)
            } else {
                PhoneFriendsPage(store: store, place: place)
            }
        }
        .background { PhoneDestinationBackground() }
        .id(store.scope)
        .task(id: isInFront ? store.scope : nil) { if isInFront { await store.refreshPage() } }
        .onChange(of: store.friends) { previous, friends in
            place.reconcile(friends)
            #if DEBUG
            // The rival arrives after the list. Open the sample once he is present.
            if FriendsSamples.asked?.words.contains("portrait") == true,
               previous?.rows.contains(where: \.isRival) != true,
               let rival = friends?.rows.first(where: \.isRival) {
                place.choose(rival.id, in: friends)
            }
            #endif
        }
        .onChange(of: order, initial: true) { _, order in store.shows(order) }
        .onDisappear { store.shows(nil) }
    }
}
