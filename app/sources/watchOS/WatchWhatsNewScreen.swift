import SwiftUI

/// "What's new": every dated entry from `app/sources/Shared/releases.json`, newest
/// first, one panel per release -- the same content the iPhone shows under
/// Settings, in the Watch master style.
struct WatchWhatsNewScreen: View {
    var body: some View {
        WatchMasterScreen(title: "What's new") {
            if ReleaseLog.current.releases.isEmpty {
                WatchMasterPanel {
                    Text("Nothing recorded yet.").foregroundStyle(WatchMasterStyle.muted)
                }
            } else {
                ForEach(ReleaseLog.current.releases) { release in
                    WatchMasterPanel {
                        Text(header(for: release))
                            .font(IronroadStyle.gameFont(size: 16))
                            .foregroundStyle(WatchMasterStyle.gold)
                        ForEach(release.notes, id: \.self) { note in
                            Text(note).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .accessibilityIdentifier("watch.settings.whats-new.screen")
    }

    private func header(for release: ReleaseLog.Release) -> String {
        guard let label = release.label, !label.isEmpty else { return release.displayDate }
        return "\(release.displayDate) · \(label)"
    }
}
