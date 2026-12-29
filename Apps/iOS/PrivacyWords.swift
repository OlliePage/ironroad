import IronroadCore
import SwiftUI

/// Everything the privacy page says, at the size of the page that shows it. It is
/// in Settings on iPhone and iPad, and in the welcome one tap from Apple's button.
struct PrivacyWords: View {
    let size: CGFloat
    /// Of the whole policy. Nil while this build has no address for it.
    var policy = PrivacyCopy.policy(at: Bundle.main.object(forInfoDictionaryKey: "IronroadPrivacyPolicy"))

    var body: some View {
        VStack(alignment: .leading, spacing: size * 1.4) {
            ForEach(PrivacyCopy.sections) { section in
                VStack(alignment: .leading, spacing: size * 0.6) {
                    IronroadStyle.wordsText(section.title.uppercased(), size: size)
                        .foregroundStyle(IronroadStyle.header)
                    ForEach(section.lines, id: \.self) { line in
                        IronroadStyle.wordsText(line.words, size: size)
                            .foregroundStyle(IronroadStyle.cream)
                            .lineSpacing(size / 4)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let policy {
                Link(destination: policy) {
                    IronroadStyle.wordsText(PrivacyCopy.wholePolicy, size: size).underline()
                        .foregroundStyle(IronroadStyle.header)
                        .padding(.trailing, 8)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                // Without a style of its own the whole page would be the link: in Settings it is one row of a list.
                .buttonStyle(.plain)
                .padHover(cornerRadius: 5)
                .accessibilityIdentifier("phone.privacy.policy")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
