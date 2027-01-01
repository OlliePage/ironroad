import Observation
import SwiftUI

/// Where the player is in the list of everybody who plays, which lies over
/// Skills. `SkillsPlace` holds it, so an iPad's window that is made narrower or
/// wider shows the same place.
@MainActor @Observable
final class FriendsPlace {
    private struct Shown {
        /// The time the tab was opened that this belongs to: opened again on an
        /// iPhone, the tab starts at the player's own skills. Nil from a
        /// launch's own words, which come before there is one.
        let opening: UUID?
        var player: Int?
    }

    private var shown: Shown?
    /// "Not now", until the app is started again.
    var hasPutOffName = false

    func isOpen(in opening: UUID) -> Bool { shown.map { $0.opening == nil || $0.opening == opening } ?? false }

    /// `FriendsPresentation.Row.id` of whose levels are open, over the list on an iPhone and beside it on an iPad.
    func player(in opening: UUID) -> Int? { isOpen(in: opening) ? shown?.player : nil }

    func open(in opening: UUID?) { shown = Shown(opening: opening) }
    func choose(_ player: Int?) { shown?.player = player }
    func close() { shown = nil }

    func clear() {
        shown = nil
        hasPutOffName = false
    }

    /// The name is asked for once, over the list, of whoever has none.
    func asksName(_ friends: FriendsPresentation) -> Bool { friends.name == nil && !hasPutOffName }
}

extension View {
    /// The page underneath stays mounted and keeps its place, but it is hidden,
    /// because the panel behind both of them shows through.
    func friendsOver(_ store: FriendsStore, place: FriendsPlace, opening: UUID, isPad: Bool, isInFront: Bool) -> some View {
        let isOpen = place.isOpen(in: opening)
        // What the player can see of it now: not while their name is asked for.
        let order = isOpen && isInFront ? store.friends.flatMap { place.asksName($0) ? nil : $0.order } : nil
        return ZStack(alignment: .top) {
            self.opacity(isOpen ? 0 : 1).allowsHitTesting(!isOpen)
            if isOpen {
                Group {
                    if isPad {
                        PadFriendsPage(store: store, place: place, opening: opening, isOpen: isInFront)
                    } else {
                        PhoneFriendsPage(store: store, place: place, opening: opening)
                    }
                }
                .background { PhoneDestinationBackground() }
                .id(store.scope)
                .preference(key: PhoneShellNavigationDepthPreferenceKey.self, value: PhoneShellNavigationDepth.firstPush)
                .task(id: isInFront) { if isInFront { await store.refreshPage() } }
            }
        }
        .onChange(of: order, initial: true) { _, order in store.shows(order) }
        .onDisappear { store.shows(nil) }
    }
}
