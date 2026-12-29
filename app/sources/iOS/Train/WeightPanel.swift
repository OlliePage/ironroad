import IronroadCore
import SwiftUI

/// The weight of the set in hand, changed by a step or typed. It is the same
/// on iPhone, where it takes the place of the rest clock, and on iPad, where it
/// is a card over its button. The strip's XP follows every change.
struct WeightPanel: View {
    let kilograms: Double?
    let kind: LiftEntryKind
    let mark: String?
    let place: TrainPlace
    let isCard: Bool
    /// What goes on the bar, for a lift that has one.
    var load: PlateRule.Load?
    /// How large the bar is drawn over the figure. Nil where there is no room for it.
    var barScale: CGFloat?
    let set: (Double) -> Void

    /// The panel grows upwards by the bar, so the figure and its buttons stay where they were.
    static func barHeight(_ scale: CGFloat?, isCard: Bool) -> CGFloat {
        scale.map { LoadedBarLayout.size.height * $0 - (isCard ? 0 : 14) } ?? 0
    }
    /// The number keys come up to its foot, so while they are there it is tall enough for the lowest words.
    static func footHeight(_ scale: CGFloat?, isTyping: Bool) -> CGFloat { (isTyping ? 114 : 88) + barHeight(scale, isCard: false) }
    static func cardSize(_ scale: CGFloat?) -> CGSize { CGSize(width: 402, height: 108 + barHeight(scale, isCard: true)) }

    var body: some View {
        let step = LoadEntry.step(mark: mark)
        ZStack(alignment: .top) {
            HStack {
                button("−\(WorkoutLogCopy.number(step))", id: "train.weight.less") { set(LoadEntry.stepped(kilograms, by: -step)) }
                Spacer(minLength: 0)
                button("+\(WorkoutLogCopy.number(step))", id: "train.weight.more") { set(LoadEntry.stepped(kilograms, by: step)) }
            }
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                TrainNumberField(place: place, shown: kilograms.map(WorkoutLogCopy.number) ?? "0", size: 46, keyboard: isCard ? .numbersAndPunctuation : .decimalPad,
                                 isTypedAtOnce: false) { LoadEntry.parse($0).map(set) }
                    .accessibilityIdentifier("train.weight.typed")
                Text(WorkoutLogCopy.kilogramsHead)
                    .font(IronroadStyle.gameFont(size: 26))
                    .foregroundStyle(IronroadStyle.muted)
            }
            .frame(height: isCard ? 62 : 54)
            .offset(y: -2)
            if let caption {
                Text(caption)
                    .font(IronroadStyle.gameFont(size: 20))
                    .foregroundStyle(IronroadStyle.muted)
                    .multilineTextAlignment(.center)
                    // A long row of plates does not fit between the buttons, so it stands under them.
                    .padding(.top, (isCard ? 50 : 48) + (caption.count > 26 ? 12 : 0))
            }
        }
        .padding(.horizontal, isCard ? 14 : 16)
        .padding(.top, (isCard ? 21 : 25) + Self.barHeight(barScale, isCard: isCard))
        .overlay(alignment: .top) {
            if let load, !load.isLighterThanBar, let barScale { LoadedBar(eachSide: load.eachSide, scale: barScale).padding(.top, isCard ? 12 : 8) }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .containerIdentifier("train.panel.weight")
    }

    private var caption: String? { load.map(WorkoutLogCopy.onTheBar) ?? LoadEntry.caption(kind: kind, mark: mark) }

    private func button(_ words: String, id: String, action: @escaping () -> Void) -> some View {
        Button(words) {
            // What was half typed gives way to the step.
            if place.typed != nil { place.typed = "" }
            action()
        }
        .buttonStyle(TrainQuietButtonStyle(width: isCard ? 92 : 86, height: isCard ? 62 : 54, text: isCard ? 24 : 22))
        .frame(width: isCard ? 92 : 86)
        .accessibilityIdentifier(id)
    }
}

/// A figure that turns into a field when it is tapped. What is typed is kept by
/// the place, so that a window made another size does not lose it.
struct TrainNumberField: View {
    let place: TrainPlace
    /// The figure as it stands, seen until something is typed.
    let shown: String
    let size: CGFloat
    /// On iPad the number pads come up as a bubble over the set, and the first
    /// tap only closes it. The whole keyboard leaves the set open to a tap.
    let keyboard: UIKeyboardType
    /// The panel is only for typing, so the keys are there as it opens.
    let isTypedAtOnce: Bool
    var format: (String) -> String = { $0 }
    let keep: (String) -> Void
    @FocusState private var isTyping: Bool

    var body: some View {
        TextField("", text: Binding(get: { place.typed.map { $0.isEmpty ? "" : format($0) } ?? shown },
                                    set: { if place.typed != nil { place.typed = $0 } }),
                  prompt: Text(shown).foregroundStyle(IronroadStyle.figure.opacity(0.45)))
            .font(IronroadStyle.gameFont(size: size))
            .foregroundStyle(IronroadStyle.figure)
            .tint(IronroadStyle.figure)
            .multilineTextAlignment(.center)
            .keyboardType(keyboard)
            .autocorrectionDisabled()
            .fixedSize()
            .frame(minWidth: 44, minHeight: 44)
            .focused($isTyping)
            .onSubmit { place.panel = nil }
            .onChange(of: isTyping) { _, isTyping in place.typed = isTyping ? place.typed ?? "" : nil }
            .onChange(of: place.typed) { _, typed in if let typed { keep(typed) } }
            .onAppear { if isTypedAtOnce || place.typed != nil { isTyping = true } }
    }
}
