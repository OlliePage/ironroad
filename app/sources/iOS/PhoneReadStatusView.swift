import SwiftUI

struct PhoneReadStatusView: View {
    let lastSuccessfulUpdate: Date?
    let isLoading: Bool
    let errorMessage: String?
    let cacheErrorMessage: String?

    static let nothingYet = "Waiting for your workout progress."
    static func lastUpdated(_ time: Date) -> String {
        "Last updated \(time.formatted(date: .abbreviated, time: .shortened))"
    }
    static func state(isLoading: Bool, failed: Bool, updated: Date?) -> String {
        isLoading ? "Updating…" : failed ? "Update unavailable" : updated == nil ? "Waiting for progress" : "Up to date"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let lastSuccessfulUpdate {
                Text(Self.lastUpdated(lastSuccessfulUpdate))
                    .accessibilityIdentifier("phone.workout.last-updated")
            } else {
                Text(Self.nothingYet)
            }
            Text(Self.state(isLoading: isLoading, failed: errorMessage != nil, updated: lastSuccessfulUpdate))
            if let errorMessage { Text(errorMessage).foregroundStyle(IronroadStyle.cream) }
            if let cacheErrorMessage { Text(cacheErrorMessage).foregroundStyle(IronroadStyle.cream) }
        }
        .font(.system(size: 12))
        .foregroundStyle(IronroadStyle.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerIdentifier("phone.workout.read-status")
    }
}
