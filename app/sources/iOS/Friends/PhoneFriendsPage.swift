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
                } else if let player = friends.rows.first(where: { $0.id == place.player(in: opening) }) {
                    FriendProfileView(store: store, player: player)
                        .id(player.id)
                        .padding(.bottom, PhoneShellOverlayLayout.resourceOverlap + 6)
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
                    if store.rival?.season == nil { RivalEntry(store: store) { place.choose(FriendsPresentation.rival) } }
                    ForEach(friends.rows) { row in
                        Button { place.choose(row.id) } label: { FriendsRow(row: row, opens: true) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("phone.friends.player.\(row.id)")
                    }
                    if store.rival?.season != nil { RivalEntry(store: store) { place.choose(FriendsPresentation.rival) } }
                }
                .padding(.top, 8)
                .padding(.horizontal, 1)
            }
            .contentMargins(.bottom, PhoneShellOverlayLayout.resourceOverlap + 6, for: .scrollContent)
            .scrollIndicators(.hidden)
            .refreshable { await store.refreshPage() }
        }
    }
}
