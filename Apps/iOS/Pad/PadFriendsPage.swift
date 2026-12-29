import IronroadCore
import SwiftUI

/// Everybody who plays, on an iPad: the ranked list, and one player's levels
/// beside it.
struct PadFriendsPage: View {
    let store: FriendsStore
    let place: FriendsPlace
    let opening: UUID
    /// False while another page covers this one, which stays mounted.
    let isOpen: Bool
    @Environment(\.shellLayout) private var shellLayout

    var body: some View {
        GeometryReader { proxy in
            Group {
                if let friends = store.friends, !place.asksName(friends), proxy.size.width >= PadPanes.twoPanes {
                    panes(friends, width: proxy.size.width)
                } else {
                    // A narrow window, and a page with one thing on it.
                    PhoneFriendsPage(store: store, place: place, opening: opening)
                        .frame(maxWidth: 480)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: max(0, proxy.size.height - shellLayout.pageBottomMargin), alignment: .top)
        }
        .padPageKeys(isOpen) { keys }
        .containerIdentifier("pad.friends.screen")
    }

    private func panes(_ friends: FriendsPresentation, width: CGFloat) -> some View {
        let chosen = shown(in: friends)
        return HStack(alignment: .top, spacing: PadPanes.gap) {
            VStack(spacing: 0) {
                PhonePanelBackRow { place.close() }
                FriendsHeading(FriendsCopy.title, size: PadPanes.Size.cardTitle)
                FriendsPassedLine(names: store.passed)
                FriendsProblemLine(problem: store.problem)
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(friends.rows) { row in
                            Button { place.choose(row.id) } label: {
                                FriendsRow(row: row, height: 60)
                                    .padChosen(row.id == chosen.id, cornerRadius: 6)
                            }
                            .buttonStyle(.plain)
                            .padHover(cornerRadius: 6)
                            .accessibilityIdentifier("pad.friends.player.\(row.id)")
                        }
                    }
                    .padding(.top, 10)
                    .padding(.horizontal, 1)
                }
                .scrollIndicators(.hidden)
                .refreshable { await store.refresh() }
            }
            .frame(width: min(400, (width * 0.4).rounded(.down)))
            levels(of: chosen)
        }
    }

    private func levels(of player: FriendsPresentation.Row) -> some View {
        VStack(spacing: 12) {
            FriendsHeading(player.name, size: PadPanes.Size.pageTitle)
            FriendLevelsGrid(levels: player.levels, columns: 3, name: PadPanes.Size.body, level: PadPanes.Size.pageTitle)
            FriendsTotalLine(total: player.levels.totalLevel, size: PadPanes.Size.body, height: 32)
        }
        .padWorkPane()
        .containerIdentifier("pad.friends.levels")
    }

    /// The pane always has somebody in it: the first of the others, or the player when they are alone.
    private func shown(in friends: FriendsPresentation) -> FriendsPresentation.Row {
        friends.rows.first { $0.id == place.player(in: opening) } ?? friends.rows.first { !$0.isYou } ?? friends.rows[0]
    }

    /// The names are the ones iPadOS lists while Command is held.
    @ViewBuilder
    private var keys: some View {
        if let friends = store.friends, !place.asksName(friends) {
            Button("Player above") { move(-1, in: friends) }.keyboardShortcut(.upArrow, modifiers: [])
            Button("Player below") { move(1, in: friends) }.keyboardShortcut(.downArrow, modifiers: [])
        }
        Button("Back") { place.close() }.keyboardShortcut("[")
    }

    private func move(_ steps: Int, in friends: FriendsPresentation) {
        let rows = friends.rows, chosen = shown(in: friends)
        guard let index = rows.firstIndex(where: { $0.id == chosen.id }), rows.indices.contains(index + steps) else { return }
        place.choose(rows[index + steps].id)
    }
}
