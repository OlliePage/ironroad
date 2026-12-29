import SwiftUI

/// Words that keep the iPhone's own face and size, and are set larger in the
/// house's on iPad.
struct ShellWords: View {
    let words: String
    let size: CGFloat
    @Environment(\.shellLayout) private var layout

    init(_ words: String, size: CGFloat) {
        self.words = words
        self.size = size
    }

    var body: some View {
        layout.style == .pad ? IronroadStyle.numberText(words, size: size) : Text(words)
    }
}

/// The small stone button in a banner, such as "Oldest".
struct PadNoticeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(IronroadStyle.gameFont(size: PadPanes.Size.body))
            .foregroundStyle(IronroadStyle.figure)
            .padding(.horizontal, 14)
            .frame(minWidth: 78, minHeight: 46)
            .stoneSurface(IronroadStyle.phoneSelectedTile, border: IronroadStyle.phoneBronze,
                          cornerRadius: 5, seed: 9_701)
            .contentShape(Rectangle())
            .brightness(configuration.isPressed ? -0.06 : 0)
            .padHover(cornerRadius: 5)
    }
}

/// What lies between an open panel and the page behind it. It never lights up
/// or dims when it is pressed.
struct PadVeilButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

/// The point that joins the Notifications panel to the bell it hangs from.
struct PadBellPointer: View {
    static let height: CGFloat = 9

    var body: some View {
        ZStack {
            Path { path in
                path.move(to: CGPoint(x: 0, y: 10))
                path.addLine(to: CGPoint(x: 10, y: 0))
                path.addLine(to: CGPoint(x: 20, y: 10))
            }
            .fill(Color(red: 0.165, green: 0.18, blue: 0.143))
            Path { path in
                path.move(to: CGPoint(x: 0.5, y: 9.5))
                path.addLine(to: CGPoint(x: 10, y: 0))
                path.addLine(to: CGPoint(x: 19.5, y: 9.5))
            }
            .stroke(IronroadStyle.phoneBronze, lineWidth: 1)
        }
        .frame(width: 20, height: 10)
        .allowsHitTesting(false)
    }
}

extension View {
    /// The bell at the size the strip has it, in a banner on iPad.
    func padNoticeBell(_ isPad: Bool) -> some View {
        transformEnvironment(\.font) { if isPad { $0 = IronroadStyle.gameFont(size: 23) } }
            .tint(isPad ? IronroadStyle.cream : nil)
            .padHover()
    }
}
