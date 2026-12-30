import IronroadCore
import SwiftUI

/// Everybody who plays, on an iPhone: the ranked list, one player's levels over
/// it, and first the player's own name, if they have not given one.
struct PhoneFriendsPage: View {
    let store: FriendsStore
    let place: FriendsPlace
    let opening: UUID

    var body: some View {
        VStack(spacing: 0) {
            PhonePanelBackRow(action: back)
            if let friends = store.friends {
                if place.asksName(friends) {
                    name
                } else if let player = friends.other(place.player(in: opening)) {
                    levels(of: player)
                } else {
                    list(friends)
                }
            } else {
                FriendsHeading(FriendsCopy.title)
                FriendsWaiting(store: store)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .containerIdentifier("phone.friends.screen")
    }

    private func back() {
        if place.player(in: opening) == nil { place.close() } else { place.choose(nil) }
    }

    private var name: some View {
        VStack(spacing: 14) {
            FriendsHeading(FriendsCopy.yourName)
            FriendNameForm(store: store, putOff: { place.hasPutOffName = true })
            Spacer(minLength: 0)
        }
        // The field and SAVE are above it.
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    private func list(_ friends: FriendsPresentation) -> some View {
        VStack(spacing: 0) {
            FriendsHeading(FriendsCopy.title)
            FriendsPassedLine(store: store)
            FriendsProblemLine(problem: store.problem)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(friends.rows) { row in
                        if row.isYou {
                            FriendsRow(row: row)
                        } else {
                            Button { place.choose(row.id) } label: { FriendsRow(row: row, opens: true) }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("phone.friends.player.\(row.id)")
                        }
                    }
                }
                .padding(.top, 8)
                .padding(.horizontal, 1)
            }
            .contentMargins(.bottom, PhoneShellOverlayLayout.resourceOverlap + 6, for: .scrollContent)
            .scrollIndicators(.hidden)
            .refreshable { await store.refresh() }
        }
    }

    private func levels(of player: FriendsPresentation.Row) -> some View {
        VStack(spacing: 8) {
            #if DEBUG
            if AppraisalReview.enabled, let own = store.friends?.rows.first(where: { $0.isYou }) {
                AppraisalLevels(own: own, player: player)
            } else { FriendsHeading(player.name) }
            #else
            FriendsHeading(player.name)
            #endif
            FriendLevelsGrid(levels: player.levels, columns: 3)
            FriendsTotalLine(total: player.levels.totalLevel)
        }
        .padding(.bottom, PhoneShellOverlayLayout.resourceOverlap + 6)
    }
}
