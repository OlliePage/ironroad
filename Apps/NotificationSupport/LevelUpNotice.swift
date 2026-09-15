import IronroadCore
import SwiftUI

/// Exact stored summary copy with channel-sized art. This view has no receipt
/// or progression model; callers provide either canonical or validated preview
/// content, and keep their own existing action/acknowledgement boundaries.
struct LevelUpNotice: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    static let ink = Color(red: 0.12, green: 0.10, blue: 0.08)
    static let blue = Color(red: 0.08, green: 0.08, blue: 0.62)

    let subject: LevelUpSubject
    let title: String
    let bodyText: String
    var iconSize: CGFloat = 44
    var bodyLineLimit: Int? = 3

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 12) {
                    icon
                    copy
                }
            } else {
                HStack(spacing: 12) {
                    icon
                    copy
                }
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 17)
        .background { LevelUpParchment() }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var icon: some View {
        LevelUpSubjectIcon(subject: subject)
            .frame(width: iconSize, height: iconSize)
            .accessibilityIdentifier("notification.level-up.icon")
    }

    private var copy: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(IronroadStyle.gameFont(size: 21))
                .foregroundStyle(Self.blue)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 1 : nil)
                .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 0.5 : 1)
                .fixedSize(horizontal: false, vertical: true)
            Text(bodyText)
                .font(IronroadStyle.gameFont(size: 18))
                .foregroundStyle(Self.ink)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : bodyLineLimit)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
