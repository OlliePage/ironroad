import IronroadCore
import SwiftUI

/// What the workout did about fading. The rust breaks off each skill it saved,
/// one after another, and under them stand the ones still fading and the
/// workout that would hold most of those.
struct PhoneWorkoutSavedPanel: View {
    let payload: WorkoutSavedPayload
    /// Drawn with the rust already gone, for a result that opens finished.
    let isFinished: Bool
    /// The iPad stands those still fading in its side column.
    var showsStillFading = true
    @State private var freed = 0

    private var isCompact: Bool { payload.saved.count > 3 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !payload.saved.isEmpty {
                Text("\(payload.saved.count) SAVED").font(IronroadStyle.gameFont(size: 28)).foregroundStyle(IronroadStyle.figure)
                    .lineLimit(1)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: isCompact ? 4 : 3), spacing: 8) {
                    ForEach(Array(payload.saved.enumerated()), id: \.element.id) { index, saved in
                        SavedSkillTile(saved: saved, isCompact: isCompact, isFree: isFinished || freed > index)
                    }
                }
            }
            if showsStillFading { StillFadingCard(payload: payload) }
        }
        .containerIdentifier("phone.outcome.saved")
        .task {
            guard !isFinished else { return }
            for index in payload.saved.indices {
                do { try await Task.sleep(for: .milliseconds(index == 0 ? 900 : isCompact ? 250 : 600)) } catch { return }
                withAnimation(.easeIn(duration: 0.55)) { freed = index + 1 }
            }
        }
    }
}

/// What the workout left fading, and the one that would hold most of it.
struct StillFadingCard: View {
    let payload: WorkoutSavedPayload

    var body: some View {
        if !payload.stillFading.isEmpty { card }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("\(payload.stillFading.count) STILL IN ATROPHY").font(IronroadStyle.gameFont(size: 20))
                .foregroundStyle(IronroadStyle.fadedLevel).lineLimit(1)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 6), spacing: 5) {
                ForEach(payload.stillFading) { row in
                    SkillIcon(skill: row.skill).frame(width: 30, height: 30)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background { FadingStone(skill: row.skill, wear: .init(levelsLost: row.levelsLost)) }
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                }
            }
            if let next = payload.next {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(next.title) next").font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.cream)
                            .lineLimit(2)
                        Text("holds \(next.skills.count) more").font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.progress)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 2) {
                        ForEach(next.skills.prefix(5), id: \.self) { SkillIcon(skill: $0).frame(width: 28, height: 28) }
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: 0x251410), in: RoundedRectangle(cornerRadius: 5))
        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Color(hex: 0xA4553F), lineWidth: 1).allowsHitTesting(false) }
    }
}

private struct SavedSkillTile: View {
    let saved: SavedSkill
    let isCompact: Bool
    let isFree: Bool

    private var isGrown: Bool { saved.isBackToBest || saved.levelAfter > saved.bestLevel }
    private var message: String {
        saved.levelAfter > saved.bestLevel ? "NEW BEST" : saved.isBackToBest ? "BACK TO BEST" : "HOLDING"
    }

    var body: some View {
        face(level: saved.levelAfter, colour: IronroadStyle.figure, message: message)
            .background(IronroadStyle.skillStone)
            .overlay {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(isGrown ? IronroadStyle.figure : IronroadStyle.phoneBronze, lineWidth: 2)
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay { shell(isLeft: true) }
            .overlay { shell(isLeft: false) }
            .accessibilityIdentifier("phone.outcome.saved.\(saved.skill.rawValue)")
    }

    /// Half of the rust, split down the crack.
    private func shell(isLeft: Bool) -> some View {
        face(level: saved.levelBefore, colour: saved.levelBefore < saved.bestLevel ? IronroadStyle.fadedLevel : IronroadStyle.figure, message: " ")
            .background { FadingStone(skill: saved.skill, wear: .init(levelsLost: saved.bestLevel - saved.levelBefore)) }
            .clipShape(BrokenHalf(isLeft: isLeft))
            .rotationEffect(.degrees(isFree ? (isLeft ? -16 : 15) : 0))
            .offset(x: isFree ? (isLeft ? -34 : 34) : 0, y: isFree ? 50 : 0)
            .opacity(isFree ? 0 : 1)
            .allowsHitTesting(false)
    }

    private func face(level: Int, colour: Color, message: String) -> some View {
        VStack(spacing: isCompact ? 2 : 5) {
            Text(saved.skill.displayName).font(IronroadStyle.gameFont(size: isCompact ? 14 : 18)).foregroundStyle(IronroadStyle.figure)
                .lineLimit(1).minimumScaleFactor(0.7)
            SkillIcon(skill: saved.skill).frame(width: isCompact ? 42 : 68, height: isCompact ? 42 : 68)
            Text("\(level)").font(IronroadStyle.gameFont(size: isCompact ? 25 : 34)).foregroundStyle(colour)
                .lineLimit(1).shadow(color: .black, radius: 0, x: 1, y: 1)
            if !isCompact {
                Text(message).font(IronroadStyle.gameFont(size: 15)).lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(isGrown ? IronroadStyle.figure : IronroadStyle.progress)
            }
        }
        .padding(.horizontal, 4).padding(.vertical, 9)
        .frame(maxWidth: .infinity)
    }
}

private struct BrokenHalf: Shape {
    let isLeft: Bool
    /// The crack, from the top: how far across it runs at each height.
    private static let crack: [(x: CGFloat, y: CGFloat)] = [(0.46, 0), (0.54, 0.16), (0.44, 0.33), (0.57, 0.52), (0.45, 0.70), (0.54, 0.86), (0.48, 1)]

    func path(in rect: CGRect) -> Path {
        let edge = isLeft ? rect.minX : rect.maxX
        return Path { path in
            path.move(to: CGPoint(x: edge, y: rect.minY))
            for point in Self.crack { path.addLine(to: CGPoint(x: rect.minX + rect.width * point.x, y: rect.minY + rect.height * point.y)) }
            path.addLine(to: CGPoint(x: edge, y: rect.maxY))
            path.closeSubpath()
        }
    }
}
