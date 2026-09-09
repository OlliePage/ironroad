import SwiftUI

/// The supplied Watch concepts use dark material behind warm type and pixel
/// artwork. Keep this palette local to the new workout screens.
enum WatchWorkoutStyle {
    static let background = Color(red: 0.035, green: 0.039, blue: 0.035)
    static let panel = Color(red: 0.082, green: 0.086, blue: 0.075)
    static let raised = Color(red: 0.125, green: 0.125, blue: 0.098)
    static let inset = Color(red: 0.047, green: 0.051, blue: 0.043)
    static let bronze = Color(red: 0.384, green: 0.322, blue: 0.204)
    static let gold = Color(red: 0.894, green: 0.765, blue: 0.400)
    static let cream = Color(red: 0.886, green: 0.847, blue: 0.749)
    static let muted = Color(red: 0.702, green: 0.667, blue: 0.580)
}

/// These wrappers affect presentation only; controls retain native behavior.
struct WatchWorkoutPanel<Content: View>: View {
    let title: String
    let seed: UInt64
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(IronroadStyle.gameFont(size: 15))
                .foregroundStyle(WatchWorkoutStyle.gold)
                .fixedSize(horizontal: false, vertical: true)
            content
                .font(.footnote)
                .foregroundStyle(WatchWorkoutStyle.cream)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(WatchWorkoutStyle.panel, border: WatchWorkoutStyle.bronze.opacity(0.65),
                      cornerRadius: 8, seed: seed)
    }
}

struct WatchWorkoutButtonStyle: ButtonStyle {
    var emphasized = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(IronroadStyle.gameFont(size: 17))
            .foregroundStyle(emphasized ? WatchWorkoutStyle.gold : WatchWorkoutStyle.cream)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 7)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 38)
            .stoneSurface(emphasized ? WatchWorkoutStyle.raised : WatchWorkoutStyle.inset,
                          border: WatchWorkoutStyle.bronze, cornerRadius: 7, seed: 3_702)
            .contentShape(RoundedRectangle(cornerRadius: 7))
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
                .foregroundStyle(WatchWorkoutStyle.muted)
            content
                .font(.body)
                .tint(WatchWorkoutStyle.gold)
                .foregroundStyle(WatchWorkoutStyle.cream)
                .padding(3)
                .frame(maxWidth: .infinity, minHeight: 38)
                .stoneSurface(WatchWorkoutStyle.inset, border: WatchWorkoutStyle.bronze.opacity(0.6),
                              cornerRadius: 6, seed: 3_703)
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
                .frame(width: 42, height: 42)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(IronroadStyle.gameFont(size: 17))
                    .foregroundStyle(WatchWorkoutStyle.gold)
                content
                    .font(.footnote)
                    .foregroundStyle(WatchWorkoutStyle.cream)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(WatchWorkoutStyle.panel, border: WatchWorkoutStyle.bronze,
                      cornerRadius: 8, seed: 3_704)
        .contentShape(RoundedRectangle(cornerRadius: 8))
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
                    .foregroundStyle(WatchWorkoutStyle.gold)
                    .accessibilityLabel("Total level \(totalLevel)")
                Text("Total level")
                    .foregroundStyle(WatchWorkoutStyle.muted)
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
                .foregroundStyle(WatchWorkoutStyle.cream)
            Text(date.formatted(date: .abbreviated, time: .shortened))
                .font(.footnote)
                .foregroundStyle(WatchWorkoutStyle.muted)
            Text(detail)
                .font(.footnote)
                .foregroundStyle(WatchWorkoutStyle.gold)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(WatchWorkoutStyle.panel, border: WatchWorkoutStyle.bronze.opacity(0.7),
                      cornerRadius: 8, seed: 3_705)
        .contentShape(RoundedRectangle(cornerRadius: 8))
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
                Image("NavLog")
                    .resizable()
                    .renderingMode(.original)
                    .interpolation(.none)
                    .antialiased(false)
                    .scaledToFit()
                    .frame(width: 32, height: 32)
                    .accessibilityHidden(true)
                Text("WORKOUT")
                    .font(IronroadStyle.gameFont(size: 15))
                    .foregroundStyle(WatchWorkoutStyle.gold)
            }
            Text(title)
                .font(.headline)
                .foregroundStyle(WatchWorkoutStyle.cream)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(metadata)
                .font(.footnote)
                .foregroundStyle(WatchWorkoutStyle.muted)
            Text("+\(xpText) XP")
                .font(IronroadStyle.gameFont(size: 22))
                .foregroundStyle(WatchWorkoutStyle.gold)
                .accessibilityLabel("\(xpText) XP gained")
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(WatchWorkoutStyle.panel, border: WatchWorkoutStyle.bronze,
                      cornerRadius: 8, seed: 1_900)
        .accessibilityElement(children: .combine)
    }
}
