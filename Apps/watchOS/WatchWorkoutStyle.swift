import SwiftUI

/// The workout-only screens use the same stone, art and type as Watch Settings.
/// These wrappers affect presentation only; controls retain native behavior.
struct WatchWorkoutPanel<Content: View>: View {
    let title: String
    let seed: UInt64
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(IronroadStyle.gameFont(size: 15))
                .foregroundStyle(IronroadStyle.levelUp)
                .fixedSize(horizontal: false, vertical: true)
            content
                .font(.footnote)
                .foregroundStyle(IronroadStyle.cream)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(WatchOSRSStyle.darkWell, border: WatchOSRSStyle.bronze.opacity(0.7),
                      cornerRadius: 3, seed: seed)
    }
}

struct WatchWorkoutButtonStyle: ButtonStyle {
    var emphasized = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(IronroadStyle.gameFont(size: 17))
            .foregroundStyle(emphasized ? IronroadStyle.figure : IronroadStyle.cream)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 7)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 38)
            .stoneSurface(emphasized ? WatchOSRSStyle.warmStone : WatchOSRSStyle.panel,
                          border: WatchOSRSStyle.bronze, cornerRadius: 3, seed: 3_702)
            .contentShape(RoundedRectangle(cornerRadius: 3))
            .brightness(configuration.isPressed ? 0.08 : 0)
            .opacity(isEnabled ? 1 : 0.48)
    }
}

struct WatchWorkoutField<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(IronroadStyle.gameFont(size: 13))
                .foregroundStyle(IronroadStyle.muted)
            content
                .font(.body)
                .tint(IronroadStyle.levelUp)
                .foregroundStyle(IronroadStyle.cream)
                .padding(3)
                .frame(maxWidth: .infinity, minHeight: 38)
                .stoneSurface(WatchOSRSStyle.statusWell, border: WatchOSRSStyle.bronze.opacity(0.65),
                              cornerRadius: 3, seed: 3_703)
        }
    }
}

struct WatchWorkoutNavigationLabel<Content: View>: View {
    let assetName: String
    let title: String
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 9))
        layout {
            Image(assetName)
                .resizable()
                .renderingMode(.original)
                .interpolation(.none)
                .antialiased(false)
                .scaledToFit()
                .frame(width: 34, height: 34)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(IronroadStyle.gameFont(size: 18))
                    .foregroundStyle(IronroadStyle.figure)
                content
                    .font(.footnote)
                    .foregroundStyle(IronroadStyle.cream)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(WatchOSRSStyle.panel, border: WatchOSRSStyle.bronze,
                      cornerRadius: 3, seed: 3_704, shadow: true)
        .contentShape(RoundedRectangle(cornerRadius: 3))
    }
}

struct WatchWorkoutStatsCard: View {
    let totalLevel: Int?
    let message: String?

    var body: some View {
        WatchWorkoutNavigationLabel(assetName: "NavSkills", title: "STATS") {
            if let totalLevel {
                Text("\(totalLevel)")
                    .font(IronroadStyle.gameFont(size: 31))
                    .foregroundStyle(IronroadStyle.figure)
                    .accessibilityLabel("Total level \(totalLevel)")
                Text("Total level")
                    .foregroundStyle(IronroadStyle.muted)
                    .accessibilityHidden(true)
            } else {
                Text("Open your skill levels")
            }
            if let message { Text(message).foregroundStyle(IronroadStyle.lagging) }
        }
    }
}

struct WatchWorkoutRecordLabel: View {
    let title: String
    let date: Date
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
                .foregroundStyle(IronroadStyle.cream)
            Text(date.formatted(date: .abbreviated, time: .shortened))
                .font(.footnote)
                .foregroundStyle(IronroadStyle.muted)
            Text(detail)
                .font(.footnote)
                .foregroundStyle(IronroadStyle.levelUp)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(WatchOSRSStyle.panel, border: WatchOSRSStyle.bronze.opacity(0.7),
                      cornerRadius: 3, seed: 3_705)
        .contentShape(RoundedRectangle(cornerRadius: 3))
    }
}

/// Workout names have no useful length bound. Keep their width independent of
/// the decorative icon and XP figure, especially on the 40 mm display.
struct WatchWorkoutDetailHeader: View {
    let title: String
    let metadata: String
    let xpText: String

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                PixelIcon(rows: WatchPixelArt.book)
                    .frame(width: 24, height: 24)
                    .accessibilityHidden(true)
                Text("WORKOUT")
                    .font(IronroadStyle.gameFont(size: 15))
                    .foregroundStyle(IronroadStyle.header)
            }
            Text(title)
                .font(.headline)
                .foregroundStyle(IronroadStyle.cream)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(metadata)
                .font(.footnote)
                .foregroundStyle(IronroadStyle.muted)
            Text("+\(xpText) XP")
                .font(IronroadStyle.gameFont(size: 22))
                .foregroundStyle(IronroadStyle.figure)
                .accessibilityLabel("\(xpText) XP gained")
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(WatchOSRSStyle.panel, border: WatchOSRSStyle.darkBronze,
                      cornerRadius: 3, seed: 1_900, shadow: true)
        .accessibilityElement(children: .combine)
    }
}
