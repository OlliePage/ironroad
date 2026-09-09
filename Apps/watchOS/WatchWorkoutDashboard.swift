import SwiftUI

enum WatchWorkoutDashboardDestination: String, CaseIterable, Identifiable {
    case stats, results, workouts, settings

    var id: Self { self }
    var title: String {
        switch self {
        case .stats: "Stats"
        case .results: "Results"
        case .workouts: "Workouts"
        case .settings: "Settings"
        }
    }
    var assetName: String {
        switch self {
        case .stats: "NavSkills"
        case .results: "NavQuests"
        case .workouts: "NavLog"
        case .settings: "NavSettings"
        }
    }
    var route: WatchOutcomeDestination {
        switch self {
        case .stats: .skills
        case .results: .results
        case .workouts: .workouts
        case .settings: .settings
        }
    }
}

/// A view of existing recorded state. Navigation leaves all reads and receipt
/// ownership with the app's existing hub and coordinator.
struct WatchWorkoutDashboard: View {
    let width: CGFloat
    let totalLevel: Int?
    let unseenCount: Int?
    var isRefreshing = false
    var onRefresh: () -> Void = {}
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize > .large {
            VStack(spacing: 9) {
                Button(action: onRefresh) {
                VStack(spacing: 3) {
                    Text("Total level").font(.headline).foregroundStyle(WatchWorkoutStyle.cream)
                    Text(totalLevel.map(String.init) ?? "—")
                        .font(IronroadStyle.gameFont(size: 30))
                        .foregroundStyle(WatchWorkoutStyle.gold)
                    Text(isRefreshing ? "Refreshing…" : "Refresh").font(.footnote)
                }
                }
                .buttonStyle(.plain)
                .disabled(isRefreshing)
                .accessibilityLabel("Refresh levels")
                .accessibilityValue(totalLevel.map { "Total level \($0)" } ?? "Not loaded")
                .accessibilityIdentifier("watch.workouts.refresh")
                ForEach(WatchWorkoutDashboardDestination.allCases) { item in
                    link(item, compact: false, side: width)
                }
            }
        } else {
            let side = max(44, min(52, width * 0.285))
            let centreWidth = max(54, width - side * 2 - 8)
            ZStack {
                Circle()
                    .stroke(WatchWorkoutStyle.bronze.opacity(0.5), lineWidth: 0.7)
                    .frame(width: width - side * 0.75)
                Circle()
                    .stroke(WatchWorkoutStyle.bronze.opacity(0.22), lineWidth: 0.5)
                    .frame(width: width - side * 0.6)
                Button(action: onRefresh) {
                VStack(spacing: 0) {
                    Text("TOTAL").font(IronroadStyle.gameFont(size: 9))
                    Text("LEVEL").font(IronroadStyle.gameFont(size: 9))
                    Text(totalLevel.map(String.init) ?? "—")
                        .font(IronroadStyle.gameFont(size: 24))
                        .foregroundStyle(WatchWorkoutStyle.gold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 8, weight: .medium))
                        .padding(.top, 2)
                }
                .foregroundStyle(WatchWorkoutStyle.muted)
                .frame(width: centreWidth, height: centreWidth)
                .background(Circle().fill(WatchWorkoutStyle.panel))
                .overlay(Circle().stroke(WatchWorkoutStyle.bronze, lineWidth: 0.7))
                .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(isRefreshing)
                .accessibilityLabel("Refresh levels")
                .accessibilityValue(totalLevel.map { "Total level \($0)" } ?? "Not loaded")
                .accessibilityIdentifier("watch.workouts.refresh")
                ForEach(WatchWorkoutDashboardDestination.allCases) { item in
                    link(item, compact: true, side: side)
                        .position(position(item, side: side))
                }
            }
            .frame(width: width, height: width)
        }
    }

    private func position(_ item: WatchWorkoutDashboardDestination, side: CGFloat) -> CGPoint {
        switch item {
        case .stats: CGPoint(x: width / 2, y: width - side / 2)
        case .results: CGPoint(x: width / 2, y: side / 2)
        case .workouts: CGPoint(x: width - side / 2, y: width / 2)
        case .settings: CGPoint(x: side / 2, y: width / 2)
        }
    }

    private func link(_ item: WatchWorkoutDashboardDestination, compact: Bool, side: CGFloat) -> some View {
        NavigationLink(value: item.route) {
            VStack(alignment: compact ? .center : .leading, spacing: compact ? 1 : 7) {
                Image(item.assetName)
                    .resizable().renderingMode(.original)
                    .interpolation(.none).antialiased(false).scaledToFit()
                    .frame(width: compact ? side * 0.61 : 38, height: compact ? side * 0.61 : 38)
                    .accessibilityHidden(true)
                Text(compact ? item.title.uppercased() : item.title)
                    .font(compact ? IronroadStyle.gameFont(size: 9) : .headline)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: compact ? nil : .infinity,
                           alignment: compact ? .center : .leading)
            }
            .foregroundStyle(WatchWorkoutStyle.gold)
            .padding(compact ? 3 : 9)
            .frame(width: compact ? side : nil, height: compact ? side : nil)
            .frame(maxWidth: compact ? nil : .infinity, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(LinearGradient(colors: [WatchWorkoutStyle.raised, WatchWorkoutStyle.panel],
                                     startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(WatchWorkoutStyle.bronze, lineWidth: 0.8))
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .overlay(alignment: .topTrailing) {
                if item == .results, let unseenCount, unseenCount > 0 {
                    Text(unseenCount > 99 ? "99+" : String(unseenCount))
                        .font(.system(size: compact ? 9 : 12, weight: .semibold))
                        .foregroundStyle(WatchWorkoutStyle.gold)
                        .padding(3)
                        .background(Capsule().fill(WatchWorkoutStyle.inset))
                        .overlay(Capsule().stroke(WatchWorkoutStyle.bronze, lineWidth: 0.6))
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityValue(item == .results
            ? unseenCount.map { "\($0) unread at last check" } ?? "Unread count not loaded"
            : "")
        .accessibilityIdentifier("watch.workouts.\(item.rawValue)")
    }
}
