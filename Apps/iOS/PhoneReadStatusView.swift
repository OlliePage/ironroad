import SwiftUI

struct PhoneReadStatusView: View {
    let lastSuccessfulUpdate: Date?
    let isLoading: Bool
    let errorMessage: String?
    let cacheErrorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let lastSuccessfulUpdate {
                Text("Last updated \(lastSuccessfulUpdate.formatted(date: .abbreviated, time: .shortened))")
                    .accessibilityIdentifier("phone.workout.last-updated")
            } else {
                Text("Waiting for your workout progress.")
            }
            if isLoading { Text("Updating…") }
            if let errorMessage { Text(errorMessage).foregroundStyle(IronroadStyle.cream) }
            if let cacheErrorMessage { Text(cacheErrorMessage).foregroundStyle(IronroadStyle.cream) }
        }
        .font(.system(size: 12))
        .foregroundStyle(IronroadStyle.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.workout.read-status")
    }
}
