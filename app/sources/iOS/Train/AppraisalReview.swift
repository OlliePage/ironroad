#if DEBUG
import IronroadCore
import SwiftUI

/// Private comparisons on the isolated practice boards. Never read a player's history.
enum AppraisalReview {
    static let enabled = DeveloperLaunchMode.isIsolated && ProcessInfo.processInfo.arguments.contains("--ironroad-appraisal")
    static let opensChest = ProcessInfo.processInfo.arguments.contains("--ironroad-open-practice-chest")
    static let warmUp = ProcessInfo.processInfo.arguments.contains("--ironroad-warmup")
}

struct AppraisalMemory: View {
    let isPad: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            IronroadStyle.wordsText("A year ago, 60 kg × 5 was your best.", size: isPad ? 28 : 20)
                .foregroundStyle(TrainPalette.roadWords)
            Text("Today it was your warm-up.")
                .font(IronroadStyle.gameFont(size: isPad ? 33 : 23)).foregroundStyle(IronroadStyle.figure)
        }
        .lineLimit(1).minimumScaleFactor(0.75)
        .padding(.horizontal, isPad ? 34 : 16)
        .padding(.vertical, 7)
    }
}

struct AppraisalLevels: View {
    let own: FriendsPresentation.Row
    let player: FriendsPresentation.Row

    private struct Pair {
        let skill: Skill
        let you, them: Int
        var gap: Int { abs(you - them) }
    }

    private var closest: [Pair] {
        Skill.grid(across: 3).compactMap { skill -> Pair? in
            guard let a = own.levels.skills.first(where: { $0.skill == skill.rawValue }),
                  let b = player.levels.skills.first(where: { $0.skill == skill.rawValue }) else { return nil }
            return Pair(skill: skill, you: a.level, them: b.level)
        }.sorted { $0.gap < $1.gap }
    }

    var body: some View {
        VStack(spacing: 3) {
            HStack {
                Text("Closest skills")
                Spacer()
                Text("You").frame(width: 54)
                Text(player.name).frame(width: 85)
            }
            .font(IronroadStyle.gameFont(size: 17)).foregroundStyle(IronroadStyle.cream)
            ForEach(closest.prefix(2), id: \.skill) { pair in
                HStack {
                    SkillIcon(skill: pair.skill).frame(width: 26, height: 26)
                    Text(pair.skill.displayName).font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.cream)
                    Spacer()
                    IronroadStyle.numberText(String(pair.you), size: 23).frame(width: 54)
                    IronroadStyle.numberText(String(pair.them), size: 23).frame(width: 85)
                }
                .foregroundStyle(IronroadStyle.figure)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .modifier(PhonePanelCell())
    }
}

struct AppraisalReturn: View {
    var body: some View {
        HStack(spacing: 10) {
            TrainExerciseArt(templateID: "79D0BB3A", staysInside: true).frame(width: 82, height: 82)
            VStack(alignment: .leading, spacing: 3) {
                Text("LAST PUSH A").font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.muted)
                Text("Bench Press").font(IronroadStyle.gameFont(size: 21)).foregroundStyle(IronroadStyle.cream)
                IronroadStyle.wordsText("80 kg × 9", size: 26).foregroundStyle(IronroadStyle.figure)
                Text("Your first nine at this weight").font(IronroadStyle.gameFont(size: 16)).foregroundStyle(TrainPalette.good)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            PhoneLinkChevron().foregroundStyle(IronroadStyle.header)
        }
        .padding(12)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze, cornerRadius: 5, seed: 4_105)
    }
}

struct AppraisalWatchLink: View {
    private let ready = !ProcessInfo.processInfo.arguments.contains("--ironroad-link-needed")

    var body: some View {
        HStack(spacing: 10) {
            WatchMark(isGone: !ready, size: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(ready ? "Watch connected" : "Link your Watch")
                    .font(IronroadStyle.gameFont(size: 21))
                    .foregroundStyle(ready ? TrainPalette.good : WatchMark.amber)
                Text(ready ? "Start here. Log sets on either screen." : "Open Ironroad on your iPhone and Watch before you leave.")
                    .font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.cream)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12).modifier(FinishCardGround())
    }
}

/// A single set leads each stage of Push A. Only the paid page gets a chest or confirmed XP.
struct AppraisalFinish<Footer: View>: View {
    enum Stage: Int { case saved, received, paid }
    let stage: Stage
    let workout: String
    let xp: String
    var gain: Int?
    var tiles: [FinishTile] = []
    var showDetails: (() -> Void)?
    @ViewBuilder var footer: () -> Footer

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 18) {
                    Text(workout).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.muted)
                    best
                    progress
                    if stage == .paid {
                        VStack(spacing: 2) {
                            IronroadStyle.numberText(xp + " XP", size: 46).foregroundStyle(IronroadStyle.figure)
                            if let gain { Text(WorkoutLogCopy.onLastTime(gain)).foregroundStyle(TrainPalette.good) }
                        }
                        FinishPrizes(tiles: tiles, sizes: .phone)
                        if let showDetails {
                            Button("Skills and records", action: showDetails)
                                .buttonStyle(TrainQuietButtonStyle(height: 48, text: 21))
                        }
                    } else {
                        PhoneLogIcon.journal.frame(width: 94, height: 94)
                        VStack(spacing: 8) {
                            Text(stage == .saved ? "Saved on this iPhone" : "Workout received")
                                .font(IronroadStyle.gameFont(size: 27)).foregroundStyle(TrainPalette.good)
                            Text(stage == .saved ? "No signal. This workout will send automatically when you reconnect." :
                                    "Your XP is being worked out. You can leave now and check the Log later.")
                                .multilineTextAlignment(.center).foregroundStyle(IronroadStyle.cream)
                            IronroadStyle.wordsText("Estimated XP  " + xp, size: 19).foregroundStyle(IronroadStyle.muted)
                                .padding(.top, 5)
                        }
                        .padding(.horizontal, 10)
                    }
                }
                .font(IronroadStyle.gameFont(size: 20))
                .padding(.vertical, 8)
            }
            .scrollBounceBehavior(.basedOnSize)
            footer()
        }
        .padding(.bottom, FinishSizes.phone.foot + 4)
    }

    private var best: some View {
        HStack(spacing: 4) {
            TrainExerciseArt(templateID: "79D0BB3A", staysInside: true).frame(width: 124, height: 124)
            VStack(alignment: .leading, spacing: 4) {
                Text("Bench Press").foregroundStyle(IronroadStyle.cream)
                IronroadStyle.wordsText("80 kg × 9", size: 36).foregroundStyle(IronroadStyle.figure)
                Text("One more rep than last time").font(IronroadStyle.gameFont(size: 17)).foregroundStyle(TrainPalette.good)
            }
            .lineLimit(1).minimumScaleFactor(0.72)
            Spacer(minLength: 0)
        }
        .padding(8)
        .background { Color.clear.stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze, cornerRadius: 6, seed: 4105) }
    }

    private var progress: some View {
        HStack(spacing: 0) {
            ForEach(0..<3) { index in
                let reached = index <= stage.rawValue
                VStack(spacing: 6) {
                    HStack(spacing: 0) {
                        (index == 0 ? Color.clear : reached ? TrainPalette.good : TrainPalette.quietEdge).frame(height: 2)
                        Rectangle().fill(reached ? TrainPalette.good : TrainPalette.row)
                            .frame(width: 12, height: 12).overlay { Rectangle().stroke(reached ? TrainPalette.good : TrainPalette.quietEdge) }
                        (index == 2 ? Color.clear : index < stage.rawValue ? TrainPalette.good : TrainPalette.quietEdge).frame(height: 2)
                    }
                    Text(["Saved", "Received", "XP confirmed"][index])
                        .font(IronroadStyle.gameFont(size: 16)).foregroundStyle(reached ? TrainPalette.good : IronroadStyle.muted)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
            }
        }
        .padding(.vertical, 6)
    }
}
#endif
