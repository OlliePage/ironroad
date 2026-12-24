import IronroadCore
import SwiftUI

/// Shared by the ritual screen and Inventory's stock-independent recovery
/// sheet. Checking a saved result never creates or edits its request.
struct PhoneLampRecoveryPanel: View {
    @ObservedObject var book: PhoneLampSpendBook
    let onRecovered: @MainActor () async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let request = book.pendingRequest, let grade = LampGrade(itemID: ItemID(rawValue: request.itemID)) {
                Text("Unfinished lamp spend").font(.headline)
                Text("\(request.quantity) × \(LampSpendPresentation.lampName(grade)) · \(request.skill.displayName)")
                    .fixedSize(horizontal: false, vertical: true)
                Text("Check the earlier result, even if no lamps remain in your inventory.")
                    .font(.subheadline).fixedSize(horizontal: false, vertical: true)
                Button {
                    Task { await book.retry(); await onRecovered() }
                } label: {
                    Text("Check result").frame(minHeight: 44).contentShape(Rectangle())
                }.disabled(book.isSpending || book.isStorageBlocked)
                    .accessibilityIdentifier("phone.lamp.recovery.retry")
            }
            if let message = book.resultMessage {
                Text(message).font(.headline).accessibilityIdentifier("phone.lamp.result")
            }
            if let message = book.errorMessage {
                Text(message).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("phone.lamp.error")
            }
            if book.isStorageBlocked {
                Button { book.reload() } label: {
                    Text("Try loading recovery").frame(minHeight: 44).contentShape(Rectangle())
                }
                    .accessibilityIdentifier("phone.lamp.recovery.reload")
            }
            if book.isSpending { ProgressView("Checking lamp result…") }
        }
        .foregroundStyle(IronroadStyle.cream)
        .accessibilityIdentifier("phone.lamp.recovery")
    }
}
