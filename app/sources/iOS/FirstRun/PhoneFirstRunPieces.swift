import IronroadCore
import SwiftUI

/// Colours the approved first run uses that the shared palettes do not name.
enum FirstRunPalette {
    static let line = Color(hex: 0xC9BE9C)
    static let card = Color(hex: 0x1D1910)
    static let buttonLight = Color(hex: 0xA9794A)
    static let buttonDark = Color(hex: 0x4A3018)
    static let stoneLight = Color(hex: 0x7E7E78)
    static let stoneDark = Color(hex: 0x2E2E2C)
    static let outline = Color(hex: 0x171109)
    static let ink = Color(hex: 0x1F1A14)
    static let title = Color(hex: 0x14149E)
    static let switchOn = Color(hex: 0x1F7A43)
}

private struct FirstRunIsShortKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// The iPhone is as short as an iPhone SE, so pictures shrink to keep the
    /// button on the screen.
    var firstRunIsShort: Bool {
        get { self[FirstRunIsShortKey.self] }
        set { self[FirstRunIsShortKey.self] = newValue }
    }
}

/// One screen of the first run: its content fills the height, and scrolls only
/// where a small iPhone cannot hold it.
struct FirstRunPage<Content: View>: View {
    var spacing: CGFloat = 20
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: spacing) { content }
                    .padding(.horizontal, 24)
                    .padding(.top, 16)
                    .padding(.bottom, 12)
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        }
    }
}

/// A screen in the iPhone's column, or as an iPad's window has room for it.
struct FirstRunEither<Column: View, Pad: View>: View {
    @ViewBuilder let column: () -> Column
    @ViewBuilder let pad: (FirstRunArrangement) -> Pad
    @Environment(\.firstRunArrangement) private var arrangement

    var body: some View {
        if arrangement.kind == .column { column() } else { pad(arrangement) }
    }
}

struct FirstRunHeading: View {
    let text: String
    var size: CGFloat = 46

    init(_ text: String, size: CGFloat = 46) {
        self.text = text
        self.size = size
    }

    var body: some View {
        Text(text)
            .font(IronroadStyle.gameFont(size: size))
            .foregroundStyle(IronroadStyle.figure)
            .multilineTextAlignment(.center)
            .shadow(color: .black, radius: 0, x: 2, y: 2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }
}

struct FirstRunLine: View {
    let text: String
    let size: CGFloat
    let colour: Color

    init(_ text: String, size: CGFloat = 25, colour: Color = IronroadStyle.cream) {
        self.text = text
        self.size = size
        self.colour = colour
    }

    var body: some View {
        Text(text)
            .font(IronroadStyle.gameFont(size: size))
            .foregroundStyle(colour)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }
}

/// The first run's buttons: the app's stone tile, a size up.
struct FirstRunButtonStyle: ButtonStyle {
    enum Kind { case primary, stone }
    var kind: Kind = .primary
    var size: CGFloat = 29
    var height: CGFloat = 56

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(IronroadStyle.gameFont(size: size))
            .foregroundStyle(kind == .primary ? IronroadStyle.figure : IronroadStyle.cream)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: height)
            .background {
                StoneBevel(fill: kind == .primary ? IronroadStyle.phoneSelectedTile : IronroadStyle.skillStone,
                           light: kind == .primary ? FirstRunPalette.buttonLight : FirstRunPalette.stoneLight,
                           dark: kind == .primary ? FirstRunPalette.buttonDark : FirstRunPalette.stoneDark,
                           inverted: configuration.isPressed)
                    .padding(2)
                    .background(FirstRunPalette.outline, in: RoundedRectangle(cornerRadius: 5))
            }
            .contentShape(Rectangle())
            .padHover(cornerRadius: 5)
    }
}

/// The one button each screen leads with.
struct FirstRunPrimaryButton: View {
    let label: String
    let action: () -> Void
    @Environment(\.firstRunArrangement) private var arrangement

    init(_ label: String, action: @escaping () -> Void) {
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) { Text(label) }
            .firstRunPrimary(arrangement)
    }
}

extension View {
    /// The look, the name and, on an iPad, the Return key of a screen's main button.
    func firstRunPrimary(_ arrangement: FirstRunArrangement) -> some View {
        buttonStyle(FirstRunButtonStyle(size: arrangement.either(29, pad: 36), height: arrangement.either(56, pad: 68)))
            .keyboardShortcut(arrangement.style == .pad ? .defaultAction : nil)
            .accessibilityIdentifier("phone.firstRun.primary")
    }
}

/// A quiet way off the main road, under the button.
struct FirstRunQuietButton: View {
    let label: String
    let identifier: String
    var underlined = true
    let action: () -> Void
    @Environment(\.firstRunArrangement) private var arrangement

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(IronroadStyle.gameFont(size: arrangement.either(24, pad: 29)))
                .underline(underlined)
                .foregroundStyle(FirstRunPalette.line)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
                .padHover(cornerRadius: 5)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("phone.firstRun.\(identifier)")
    }
}

/// Which of the first screens this is.
struct FirstRunPips: View {
    let current: Int
    let count = 3

    var body: some View {
        HStack(spacing: 10) {
            ForEach(0..<count, id: \.self) { index in
                Rectangle()
                    .fill(index == current ? IronroadStyle.figure : IronroadStyle.tile)
                    .frame(width: 10, height: 10)
            }
        }
    }
}

extension View {
    /// The dark card with a bronze edge that holds a form or a choice.
    func firstRunCard(edge: Color = IronroadStyle.phoneBronze) -> some View {
        background(FirstRunPalette.card)
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(edge, lineWidth: 2) }
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    /// A sunken picture frame, as on the bar and the moon.
    func firstRunFrame() -> some View {
        background(IronroadStyle.well)
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(IronroadStyle.phoneBronze, lineWidth: 3) }
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

/// The shut gate behind the screens where the player arrives.
struct FirstRunGate: View {
    let dim: Double
    /// How far up the dark under the words reaches, as a share of the height.
    let shade: Double
    var alignment = Alignment.center

    var body: some View {
        GeometryReader { proxy in
            Image("WorldClosedGate")
                .resizable().interpolation(.none).scaledToFill()
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: alignment)
                .clipped()
                .overlay(Color(hex: 0x0C0A06).opacity(dim))
                .overlay(alignment: .bottom) {
                    LinearGradient(stops: [
                        .init(color: Color(hex: 0x0C0A06).opacity(0), location: 0),
                        .init(color: Color(hex: 0x0C0A06).opacity(0.94), location: 0.45),
                        .init(color: Color(hex: 0x0C0A06).opacity(0.94), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                    .frame(height: proxy.size.height * shade)
                }
        }
        .background(IronroadStyle.background)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// The parchment the app drops in when a level goes up.
struct FirstRunLevelUp: View {
    let skill: Skill
    let level: Int
    var icon: CGFloat = 46
    var title: CGFloat = 25
    var line: CGFloat = 22

    var body: some View {
        HStack(spacing: 14) {
            SkillIcon(skill: skill).frame(width: icon, height: icon)
            VStack(alignment: .leading, spacing: 4) {
                Text(FirstRunCopy.congratulations)
                    .font(IronroadStyle.gameFont(size: title)).foregroundStyle(FirstRunPalette.title)
                Text(FirstRunCopy.levelNow(skill.displayName, level))
                    .font(IronroadStyle.gameFont(size: line)).foregroundStyle(FirstRunPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22).padding(.vertical, 18)
        .background { LevelUpParchment() }
    }
}

/// A skill and the levels it went up by.
struct FirstRunSkillTile: View {
    /// Its sizes: the iPhone's own, or an iPad's, which fill the room they get.
    struct Measures {
        var icon: CGFloat, name: CGFloat, from: CGFloat, to: CGFloat
        var iconInset = CGSize(width: 6, height: 12)
        var nameInset = CGSize(width: 7, height: 6)
        var levelInset = CGSize(width: 8, height: 14)
        var bar: CGFloat = 3, barInset: CGFloat = 5
        var height: CGFloat?
    }

    let gain: FirstRunSession.SkillGain
    var measures: Measures?
    @Environment(\.firstRunIsShort) private var isShort

    var body: some View {
        let measures = self.measures
            ?? Measures(icon: isShort ? 40 : 48, name: 19, from: 18, to: 27, height: isShort ? 76 : 92)
        ZStack {
            SkillIcon(skill: gain.skill).frame(width: measures.icon, height: measures.icon)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .padding(.leading, measures.iconInset.width).padding(.bottom, measures.iconInset.height)
            Text(gain.skill.displayName)
                .font(IronroadStyle.gameFont(size: measures.name)).foregroundStyle(IronroadStyle.figure)
                .lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.trailing, measures.nameInset.width).padding(.top, measures.nameInset.height)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(gain.from) to")
                    .font(IronroadStyle.gameFont(size: measures.from)).foregroundStyle(FirstRunPalette.line)
                Text("\(gain.to)")
                    .font(IronroadStyle.gameFont(size: measures.to)).foregroundStyle(IronroadStyle.figure)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(.trailing, measures.levelInset.width).padding(.bottom, measures.levelInset.height)
            FirstRunBar(progress: gain.progress, height: measures.bar)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(measures.barInset)
        }
        .frame(height: measures.height)
        .background(IronroadStyle.skillStone)
        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(IronroadStyle.skillBevel, lineWidth: 2) }
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

/// The green bar under a skill.
struct FirstRunBar: View {
    let progress: Double
    let height: CGFloat

    var body: some View {
        GeometryReader { proxy in
            Rectangle().fill(IronroadStyle.skillCanvas)
                .overlay(alignment: .leading) {
                    Rectangle().fill(IronroadStyle.progress)
                        .frame(width: proxy.size.width * min(1, max(0, progress)))
                }
        }
        .frame(height: height)
    }
}

/// The bench press, as the Log draws it.
struct FirstRunBenchPress: View {
    let size: CGFloat
    /// How far down the bar is: `FirstRunLift.press`.
    var drawing = 0

    var body: some View {
        // tools/art/first_run_bench_lift.py draws the others.
        Image(drawing == 0 ? "ExerciseBenchPressBarbell" : "FirstRunBenchLift\(drawing)")
            .resizable().interpolation(.none).scaledToFit()
            .frame(width: size, height: size)
    }
}
