import IronroadCore
import SwiftUI
import WatchKit

/// The one button on an item's page, with what came of it underneath.
struct WatchGearButton: View {
    @ObservedObject var gear: WatchGearStore
    let piece: WatchGearStore.Piece
    @Environment(\.watchPage) private var page

    var body: some View {
        let offer = gear.offer(for: piece)
        if let offer {
            Button(gear.sending == piece ? WatchGearCopy.sending : offer.title) {
                Task {
                    guard let isDone = await gear.act(on: piece) else { return }
                    WKInterfaceDevice.current().play(isDone ? .success : .failure)
                    // The button may be at the very bottom of the screen, with what came of it below.
                    if gear.note(for: piece) != nil { withAnimation { page?.scrollTo(Self.noteID, anchor: .center) } }
                }
            }
            .buttonStyle(WatchWorkoutButtonStyle(emphasized: true))
            .disabled(gear.sending != nil)
            .accessibilityIdentifier("watch.gear.button")
        }
        if let note = gear.note(for: piece) { WatchGearNote(text: note).id(Self.noteID) }
        if offer?.changesKit == true {
            Text(WatchGearCopy.whatCounts(for: itemID)).ironroadText(.body, size: 13).foregroundStyle(WatchWorkoutStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var itemID: ItemID? {
        guard case .bag(let itemID) = piece else { return nil }
        return itemID
    }

    private static let noteID = "watch.gear.note"
}

/// In place of a drink's page once the last one is gone: what it did.
struct WatchGearLastOne: View {
    let itemID: ItemID
    let note: String
    @Environment(\.watchPage) private var page

    var body: some View {
        WatchWorkoutPanel(title: ItemCatalog.name(of: itemID).uppercased(), seed: 3_821) { WatchGearNote(text: note) }
            .id(Self.panelID)
            // The page it replaces was longer, and had been scrolled to its button.
            .onAppear { page?.scrollTo(Self.panelID, anchor: .top) }
    }

    private static let panelID = "watch.gear.last-one"
}

struct WatchGearNote: View {
    let text: String

    var body: some View {
        Text(text).ironroadText(.body, size: 14).foregroundStyle(WatchWorkoutStyle.gold)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("watch.gear.note")
    }
}
