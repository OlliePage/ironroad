import IronroadCore
import SwiftUI

/// Everything the privacy page says, at the size of the page that shows it.
struct PrivacyWords: View {
    let size: CGFloat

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
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
