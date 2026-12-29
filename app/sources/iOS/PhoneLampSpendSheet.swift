import IronroadCore
import SwiftUI

/// Shared by the ritual screen and Inventory's stock-independent recovery
/// sheet. Checking a saved result never creates or edits its request.
struct PhoneLampRecoveryPanel: View {
    @ObservedObject var book: PhoneLampSpendBook
    let onRecovered: @MainActor () async -> Void

    static let heading = "Unfinished lamp spend"
    static let explanation = "Check the earlier result, even if no lamps remain in your inventory."
    static let check = "Check result"
    static let checking = "Checking lamp result…"
    static let reload = "Try loading recovery"
    static func request(_ request: LampSpendRequest, grade: LampGrade) -> String {
        "\(CountFormat.whole(request.quantity)) × \(LampSpendPresentation.lampName(grade)) · \(request.skill.displayName)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let request = book.pendingRequest, let grade = LampGrade(itemID: ItemID(rawValue: request.itemID)) {
                Text(Self.heading).font(.headline)
                Text(Self.request(request, grade: grade))
                    .fixedSize(horizontal: false, vertical: true)
                Text(Self.explanation)
                    .font(.subheadline).fixedSize(horizontal: false, vertical: true)
                Button {
                    Task { await book.retry(); await onRecovered() }
                } label: {
                    Text(Self.check).frame(minHeight: 44).contentShape(Rectangle())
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
                    Text(Self.reload).frame(minHeight: 44).contentShape(Rectangle())
                }
                    .accessibilityIdentifier("phone.lamp.recovery.reload")
            }
            if book.isSpending { ProgressView(Self.checking) }
        }
        .foregroundStyle(IronroadStyle.cream)
        .accessibilityIdentifier("phone.lamp.recovery")
    }
}
