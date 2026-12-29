import IronroadCore
import SwiftUI

/// Exact stored summary copy with channel-sized art. This view has no receipt
/// or progression model; callers provide either canonical or validated preview
/// content, and keep their own existing action/acknowledgement boundaries.
struct LevelUpNotice: View {
    static let ink = Color(red: 0.12, green: 0.10, blue: 0.08)
    static let blue = Color(red: 0.08, green: 0.08, blue: 0.62)

    let subject: LevelUpSubject
    let title: String
    let bodyText: String
    var iconSize: CGFloat = 44
    var bodyLineLimit: Int? = 3

    var body: some View {
        HStack(spacing: 12) {
            icon
            copy
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 17)
        .background { LevelUpParchment() }
        .contentShape(Rectangle())
    }

    private var icon: some View {
        LevelUpSubjectIcon(subject: subject)
            .frame(width: iconSize, height: iconSize)
            .accessibilityIdentifier("notification.level-up.icon")
    }

    private var copy: some View {
        VStack(alignment: .leading, spacing: 5) {
            IronroadStyle.wordsText(title, size: 21)
                .font(IronroadStyle.gameFont(size: 21))
                .foregroundStyle(Self.blue)
                .fixedSize(horizontal: false, vertical: true)
            IronroadStyle.wordsText(bodyText, size: 18)
                .font(IronroadStyle.gameFont(size: 18))
                .foregroundStyle(Self.ink)
                .lineLimit(bodyLineLimit)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
