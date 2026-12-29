import IronroadCore
import SwiftUI

/// Levels lost to atrophy, on a page of their own, as large as a level gained:
/// what fell and by how much, why, and what wins it back. One page names them
/// all, the worst first. An iPhone gives it the screen, an iPad a panel at the gate.
struct LevelsLostPage: View {
    let lost: LevelsLost
    /// Drawn as it ends, for a photograph.
    var isSettled = false
    /// The first level lands: the blow and its sound.
    let landed: () -> Void
    let close: () -> Void
    @Environment(\.shellLayout) private var layout
    @State private var fallen = 0
    @State private var jolt: CGFloat = 0
    @State private var isTold = false

    private var isPad: Bool { layout.style == .pad }
    private var tells: Bool { isSettled || isTold }

    var body: some View {
        ZStack {
            if isPad {
                PadGateBackdrop(isDimmed: true).ignoresSafeArea()
                page.padding(28)
                    .background(IronroadStyle.background, in: RoundedRectangle(cornerRadius: 10))
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(IronroadStyle.rustEdge, lineWidth: 2) }
                    .frame(maxWidth: 620, maxHeight: 860)
                    .fixedSize(horizontal: false, vertical: lost.rows.count == 1)
                    .padding(.vertical, 24)
            } else {
                IronroadStyle.background.ignoresSafeArea()
                RadialGradient(colors: [IronroadStyle.decayingTile.opacity(0.55), .clear], center: .init(x: 0.5, y: 0.3), startRadius: 20, endRadius: 330)
                    .ignoresSafeArea()
                page.padding(.horizontal, 20).padding(.vertical, 12)
            }
        }
        .containerIdentifier("phone.levels-lost")
        .task { await play() }
    }

    private var page: some View {
        VStack(spacing: isPad ? 24 : 18) {
            if lost.rows.count == 1, let row = lost.rows.first { one(row) } else { many }
            LevelLostTotal(lost: lost, size: isPad ? 34 : 28).padding(.horizontal, 4).opacity(tells ? 1 : 0)
            Button(LevelsLostCopy.close, action: close)
                .buttonStyle(SettingsButtonStyle())
                .accessibilityIdentifier("phone.levels-lost.close")
        }
    }

    private var title: some View {
        Text(LevelsLostCopy.title(lost))
            .font(IronroadStyle.gameFont(size: isPad ? 64 : 52)).foregroundStyle(IronroadStyle.fadedLevel)
            .lineLimit(1).minimumScaleFactor(0.5)
            .accessibilityIdentifier("phone.levels-lost.title")
    }

    private func one(_ row: LevelsLost.Row) -> some View {
        let hasFallen = isSettled || fallen > 0
        return VStack(spacing: isPad ? 24 : 18) {
            if !isPad { Spacer(minLength: 0) }
            LevelLostStone(row: row, hasFallen: hasFallen, height: isPad ? 220 : 196)
                .modifier(LevelLostJolt(animatableData: jolt, reach: 9))
            title.opacity(hasFallen ? 1 : 0)
            LevelLostFigures(row: row, hasFallen: hasFallen, size: isPad ? 104 : 88)
            VStack(spacing: 8) {
                Text(LevelsLostCopy.why(row)).foregroundStyle(IronroadStyle.cream)
                Text(LevelsLostCopy.winsBack(row)).foregroundStyle(row.isWonBack ? IronroadStyle.progress : IronroadStyle.figure)
            }
            .font(IronroadStyle.gameFont(size: isPad ? 27 : 23))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(16).frame(maxWidth: .infinity)
            .background(IronroadStyle.rustPanel, in: RoundedRectangle(cornerRadius: 5))
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(IronroadStyle.rustEdge, lineWidth: 1) }
            .opacity(tells ? 1 : 0)
            if !isPad { Spacer(minLength: 0) }
        }
    }

    private var many: some View {
        VStack(spacing: isPad ? 20 : 14) {
            title.padding(.top, isPad ? 0 : 10)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(Array(lost.rows.enumerated()), id: \.element.id) { index, row in
                        line(row, isWorst: index == 0, hasFallen: isSettled || fallen > index)
                    }
                }
                // The jolt goes past the edge.
                .padding(.horizontal, 2)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// The worst has the largest stone and figures, and every other the same.
    private func line(_ row: LevelsLost.Row, isWorst: Bool, hasFallen: Bool) -> some View {
        let scale: CGFloat = isPad ? 1.2 : 1
        return HStack(spacing: 12 * scale) {
            LevelLostStone(row: row, hasFallen: hasFallen, height: (isWorst ? 84 : 52) * scale)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(row.skill.displayName).font(IronroadStyle.gameFont(size: (isWorst ? 26 : 21) * scale)).foregroundStyle(IronroadStyle.cream)
                    Spacer(minLength: 0)
                    if isWorst { LevelLostFigures(row: row, hasFallen: hasFallen, size: 42 * scale) }
                }
                Text(LevelsLostCopy.shortWhy(row)).font(IronroadStyle.gameFont(size: 16 * scale)).foregroundStyle(IronroadStyle.muted)
                Text(LevelsLostCopy.shortWinsBack(row)).font(IronroadStyle.gameFont(size: 16 * scale))
                    .foregroundStyle(row.isWonBack ? IronroadStyle.progress : IronroadStyle.figure)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            if !isWorst { LevelLostFigures(row: row, hasFallen: hasFallen, size: 30 * scale) }
        }
        .padding(8 * scale)
        .background(IronroadStyle.rustPanel, in: RoundedRectangle(cornerRadius: 5))
        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(IronroadStyle.rustEdge, lineWidth: 1) }
        .modifier(LevelLostJolt(animatableData: isWorst ? jolt : 0, reach: 6))
        .accessibilityIdentifier("phone.levels-lost.\(row.skill.rawValue)")
    }

    private func play() async {
        guard !isSettled, fallen == 0 else { return }
        for index in lost.rows.indices {
            do {
                try await Task.sleep(for: .milliseconds(index == 0 ? 700 : 150))
                withAnimation(.easeIn(duration: 0.15)) { fallen = index + 1 }
                guard index == 0 else { continue }
                try await Task.sleep(for: .milliseconds(140))
            } catch { return }
            landed()
            withAnimation(.linear(duration: 0.3)) { jolt = 1 }
        }
        withAnimation(.easeOut(duration: 0.3).delay(0.35)) { isTold = true }
    }
}

/// Brings the page up at the first safe moment after a read that names a level lost.
struct LevelsLostHost: ViewModifier {
    @ObservedObject var skills: SkillGridViewModel
    let mayPresent: Bool
    let layout: ShellLayout
    @Binding var isPresented: Bool
    @State private var shown: LevelsLost?

    func body(content: Content) -> some View {
        content
            .fullScreenCover(item: $shown, onDismiss: { isPresented = false }) { lost in
                LevelsLostPage(lost: lost, landed: { CelebrationFeedback.shared.levelLost() }, close: { shown = nil })
                    .environment(\.shellLayout, layout)
                    .onAppear { skills.told(of: lost) }
            }
            .task(id: "\(skills.levelsLost?.id ?? ""):\(mayPresent)") {
                guard mayPresent, shown == nil, let lost = skills.levelsLost else { return }
                isPresented = true
                shown = lost
            }
    }
}

#if DEBUG
/// `--ironroad-levels-lost-review one` or `many`: the page as it ends, with no server.
struct LevelsLostReviewScreen: View {
    static let argument = "--ironroad-levels-lost-review"

    var body: some View {
        let arguments = ProcessInfo.processInfo.arguments
        let place = arguments.firstIndex(of: Self.argument).map { $0 + 1 } ?? 0
        GeometryReader { proxy in
            LevelsLostPage(lost: .review(arguments.indices.contains(place) ? arguments[place] : "one"), isSettled: true, landed: {}, close: {})
                .environment(\.shellLayout, ShellLayout.make(size: proxy.size, inFight: false))
        }
    }
}
#endif
