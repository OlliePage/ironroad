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
        SourceStatusCard(badge: .ironroad, title: "Ironroad") {
            PadSettingsWords(Self.state(isLoading: isLoading, failed: errorMessage != nil, updated: lastSuccessfulUpdate))
            if let errorMessage { PadSettingsWords(errorMessage) }
            if let cacheErrorMessage { PadSettingsWords(cacheErrorMessage) }
            PadSettingsWords(lastSuccessfulUpdate.map(Self.lastUpdated) ?? Self.nothingYet, size: 17, colour: IronroadStyle.muted)
                .accessibilityIdentifier("phone.workout.last-updated")
        }
        .containerIdentifier("phone.workout.read-status")
    }
}
