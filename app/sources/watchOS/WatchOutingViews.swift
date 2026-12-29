import IronroadCore
import SwiftUI

/// The outings panel: at the top of History until it has been tapped, and
/// always in Settings.
struct WatchOutingPanel: View {
    let state: WatchOutingPanelState
    let isAsking: Bool
    let look: () -> Void

    var body: some View {
        WatchMasterPanel {
            Text(WatchOutingCopy.title).ironroadText(.body).foregroundStyle(WatchMasterStyle.gold)
            ForEach(lines, id: \.self) { line in
                Text(line).ironroadText(.body, size: 13).fixedSize(horizontal: false, vertical: true)
            }
            if state == .ask {
                Button(isAsking ? WatchOutingCopy.asking : WatchOutingCopy.askAction, action: look)
                    .buttonStyle(WatchWorkoutButtonStyle(emphasized: true))
                    .disabled(isAsking)
                    .accessibilityIdentifier("watch.outings.look")
            }
        }
        .containerIdentifier("watch.outings.panel")
    }

    private var lines: [String] {
        switch state {
        case .ask: [WatchOutingCopy.ask]
        case .looking(let found): [WatchOutingCopy.looking, WatchOutingCopy.lastFound(found.map(WatchOutingTime.text))]
        case .offOnPhone: [WatchOutingCopy.offOnPhone]
        case .changesOff: [WatchOutingCopy.changesOff]
        case .notPossible: [WatchOutingCopy.notPossible]
        case .notKnown: [WatchOutingCopy.notKnown]
        }
    }
}

/// The outings still on this Watch, for the top of History.
struct WatchOutingKeptRows: View {
    let rows: [WatchOutingRow]

    var body: some View {
        ForEach(rows) { row in
            WatchMasterPanel {
                HStack(spacing: 6) {
                    WatchMasterIcon(name: "NavLog")
                    Text(ActivityDisplayCopy.title(for: row.activity)).ironroadText(.body)
                }
                Text(WatchOutingTime.text(row.endedAt)).ironroadText(.body, size: 13)
                    .foregroundStyle(WatchMasterStyle.muted)
                Text(WatchOutingCopy.reason(for: row.reason)).ironroadText(.body, size: 13)
                    .foregroundStyle(WatchMasterStyle.gold)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .containerIdentifier("watch.outings.kept.\(row.id)")
        }
    }
}

/// The panel with the store behind it, as Settings always shows it.
struct WatchOutingStatus: View {
    @ObservedObject var store: WatchOutingStore

    var body: some View {
        WatchOutingPanel(state: store.panel, isAsking: store.isAsking) { Task { await store.lookInHealth() } }
    }
}

/// The top of History: the panel until it has been tapped, then what is still
/// on this Watch.
struct WatchHistoryOutings: View {
    @ObservedObject var store: WatchOutingStore

    var body: some View {
        if store.showsPanelInHistory { WatchOutingStatus(store: store) }
        WatchOutingKeptRows(rows: store.rows)
    }
}

/// The last line of History.
struct WatchOutingFootLine: View {
    var body: some View {
        Text(WatchOutingCopy.footLine).ironroadText(.body, size: 13)
            .foregroundStyle(WatchMasterStyle.muted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("watch.outings.foot")
    }
}

enum WatchOutingTime {
    static func text(_ date: Date) -> String {
        // The time as History's own rows write theirs.
        "\(date.formatted(.dateTime.day().month(.abbreviated))) at \(date.formatted(date: .omitted, time: .shortened))"
    }
}
