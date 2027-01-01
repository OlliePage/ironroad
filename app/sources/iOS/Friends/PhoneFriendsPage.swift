import IronroadCore
import SwiftUI

/// Everybody who plays, on an iPhone: the ranked list, one player's levels over
/// it, and first the player's own name, if they have not given one.
struct PhoneFriendsPage: View {
    let store: FriendsStore
    let place: FriendsPlace

    var body: some View {
        VStack(spacing: 0) {
            if let friends = store.friends {
                if place.asksName(friends) {
                    name
                } else {
                    let player = place.player(in: friends)
                    ZStack(alignment: .top) {
                        list(friends)
                            .opacity(player == nil ? 1 : 0).allowsHitTesting(player == nil)
                        if let player {
                            VStack(spacing: 0) {
                                heading(player)
                                FriendProfileView(store: store, player: player)
                                    .id(player.id)
                                    .padding(.bottom, PhoneShellOverlayLayout.resourceOverlap + 6)
                            }
                        }
                    }
                }
            } else {
                heading(nil)
                FriendsWaiting(store: store)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .containerIdentifier("phone.friends.screen")
    }

    private func heading(_ player: FriendsPresentation.Row?) -> some View {
        HStack(spacing: 8) {
            if player == nil {
                Text("FRIENDS").font(IronroadStyle.gameFont(size: 24))
            } else {
                Button { place.choose(nil) } label: {
                    Text("‹ Friends").font(IronroadStyle.gameFont(size: 22))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .swipesBack { place.choose(nil) }
                .accessibilityIdentifier("phone.panel.back")
            }
            Spacer(minLength: 0)
            Text("TOTAL LEVEL").font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(IronroadStyle.muted)
            if let player { IronroadStyle.numberText("\(player.levels.totalLevel)", size: 24) }
        }
        .lineLimit(1)
        .foregroundStyle(IronroadStyle.figure)
        .frame(height: 44)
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
            heading(nil)
            FriendsPassedLine(store: store)
            FriendsProblemLine(problem: store.problem)
            ScrollView {
                LazyVStack(spacing: 11) {
                    if store.rival?.season == nil { RivalEntry(store: store) { place.choose(FriendsPresentation.rival) } }
                    ForEach(friends.rows) { row in
                        Button { place.choose(row.id, in: friends) } label: { FriendsRow(row: row, opens: true) }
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
