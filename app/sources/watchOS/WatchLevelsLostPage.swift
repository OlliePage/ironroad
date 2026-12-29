import IronroadCore
import SwiftUI

/// Levels lost to atrophy, on the wrist: the same page as the iPhone's, once
/// on this Watch too. The worst first, and every one of them.
struct WatchLevelsLostPage: View {
    let lost: LevelsLost
    /// Drawn as it ends, for a photograph.
    var isSettled = false
    let landed: () -> Void
    let close: () -> Void
    @State private var fallen = 0
    @State private var jolt: CGFloat = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 7) {
                if lost.rows.count == 1, let row = lost.rows.first { one(row) } else { many }
                LevelLostTotal(lost: lost, size: 19).padding(.horizontal, 2)
                Button(LevelsLostCopy.close, action: close)
                    .buttonStyle(WatchWorkoutButtonStyle(emphasized: true))
                    .accessibilityIdentifier("watch.levels-lost.close")
            }
            .padding(.horizontal, 4)
        }
        .background(Color.black)
        .containerIdentifier("watch.levels-lost")
        .task { await play() }
    }

    private var title: some View {
        Text(LevelsLostCopy.title(lost)).font(IronroadStyle.gameFont(size: 23)).foregroundStyle(IronroadStyle.rustBar)
            .lineLimit(1).minimumScaleFactor(0.5)
            .accessibilityIdentifier("watch.levels-lost.title")
    }

    @ViewBuilder
    private func one(_ row: LevelsLost.Row) -> some View {
        let hasFallen = isSettled || fallen > 0
        // The stone stands beside the figures, so that the cause is read before anything is scrolled.
        title.opacity(hasFallen ? 1 : 0)
        HStack(spacing: 10) {
            LevelLostStone(row: row, hasFallen: hasFallen, height: 44)
                .modifier(LevelLostJolt(animatableData: jolt, reach: 5))
            LevelLostFigures(row: row, hasFallen: hasFallen, size: 38)
        }
        VStack(spacing: 3) {
            Text(LevelsLostCopy.why(row)).foregroundStyle(IronroadStyle.cream)
            Text(LevelsLostCopy.winsBack(row)).foregroundStyle(row.isWonBack ? IronroadStyle.progress : IronroadStyle.figure)
        }
        .font(IronroadStyle.gameFont(size: 15)).multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(8).frame(maxWidth: .infinity)
        .background(IronroadStyle.rustPanel, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(IronroadStyle.rustEdge, lineWidth: 1) }
    }

    @ViewBuilder
    private var many: some View {
        title
        ForEach(Array(lost.rows.enumerated()), id: \.element.id) { index, row in
            let hasFallen = isSettled || fallen > index
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    LevelLostStone(row: row, hasFallen: hasFallen, height: 32)
                    Spacer(minLength: 0)
                    LevelLostFigures(row: row, hasFallen: hasFallen, size: 27)
                }
                Text(row.skill.displayName).font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.cream)
                Text(LevelsLostCopy.shortWhy(row)).foregroundStyle(IronroadStyle.muted)
                Text(LevelsLostCopy.shortWinsBack(row)).foregroundStyle(row.isWonBack ? IronroadStyle.progress : IronroadStyle.figure)
            }
            .font(IronroadStyle.gameFont(size: 14)).lineLimit(1).minimumScaleFactor(0.7)
            .padding(7).frame(maxWidth: .infinity, alignment: .leading)
            .background(IronroadStyle.rustPanel, in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(IronroadStyle.rustEdge, lineWidth: 1) }
            .modifier(LevelLostJolt(animatableData: index == 0 ? jolt : 0, reach: 4))
        }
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
    }
}

/// Brings the page up when the Watch app is open and nothing else has the face.
struct WatchLevelsLostHost: ViewModifier {
    @ObservedObject var skills: SkillGridViewModel
    let mayPresent: Bool
    @State private var shown: LevelsLost?

    func body(content: Content) -> some View {
        content
            .fullScreenCover(item: $shown) { lost in
                WatchLevelsLostPage(lost: lost, landed: Self.landed, close: { shown = nil })
                    .onAppear { skills.told(of: lost) }
            }
            .task(id: "\(skills.levelsLost?.id ?? ""):\(mayPresent)") {
                guard mayPresent, shown == nil, let lost = skills.levelsLost else { return }
                shown = lost
            }
    }

    private static func landed() {
        SystemWatchHaptics().play(.levelLost)
        if UserDefaults.standard.bool(forKey: AppSoundPreferenceStore.enabledKey) { LevelLostSpeaker.shared.play() }
    }
}
