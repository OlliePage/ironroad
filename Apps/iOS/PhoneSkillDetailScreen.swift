import FitnessXPCore
import SwiftUI

/// The ledger view behind one skill tile.
///
/// It deliberately presents only values the server has already committed.
/// Workout history can be layered below this later without reconstructing or
/// implying an XP source that is not in the payload.
struct PhoneSkillDetailScreen: View {
    let snapshot: SkillSnapshot

    var body: some View {
        ZStack {
            FitnessXPStyle.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 12) {
                    hero
                    levelProgress
                    xpLedger
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)
        }
        .preferredColorScheme(.dark)
        .navigationTitle(snapshot.skill.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(FitnessXPStyle.phoneRail, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }

    private var hero: some View {
        HStack(spacing: 16) {
            SkillIcon(skill: snapshot.skill)
                .frame(width: 112, height: 112)
                .padding(8)
                .frame(width: 132, height: 132)
                .skillTileSurface(
                    colour: FitnessXPStyle.skillStone,
                    seed: snapshot.skill.designSeed &+ 2_100,
                    cornerCut: 8
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(snapshot.skill.displayName.uppercased())
                    .font(FitnessXPStyle.gameFont(size: 24))
                    .foregroundStyle(FitnessXPStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)

                Text(snapshot.isAtMaximumLevel ? "MASTERED" : "CURRENT LEVEL")
                    .font(.system(size: 11, weight: .heavy))
                    .tracking(1)
                    .foregroundStyle(FitnessXPStyle.header)

                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(snapshot.level, format: .number.grouping(.never))
                        .foregroundStyle(FitnessXPStyle.figure)
                    Text("/")
                        .foregroundStyle(FitnessXPStyle.muted)
                    Text(LevelCurve.maximumLevel, format: .number.grouping(.never))
                        .foregroundStyle(FitnessXPStyle.figure)
                }
                .font(FitnessXPStyle.gameFont(size: 38))
                .shadow(color: .black, radius: 0, x: 1, y: 1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    "Level \(snapshot.level) of \(LevelCurve.maximumLevel)"
                )
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(
            FitnessXPStyle.phoneFrame,
            border: FitnessXPStyle.phoneBronze,
            cornerRadius: 5,
            seed: snapshot.skill.designSeed &+ 2_000,
            shadow: true
        )
    }

    private var levelProgress: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(snapshot.isAtMaximumLevel ? "MAX LEVEL" : "LEVEL PROGRESS")
                    .font(FitnessXPStyle.gameFont(size: 17))
                    .foregroundStyle(
                        snapshot.isAtMaximumLevel
                            ? FitnessXPStyle.levelUp
                            : FitnessXPStyle.cream
                    )

                Spacer()

                Text(progressLabel)
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(FitnessXPStyle.muted)
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(FitnessXPStyle.inset)
                    Rectangle()
                        .fill(
                            snapshot.isAtMaximumLevel
                                ? FitnessXPStyle.levelUp
                                : FitnessXPStyle.phoneProgress
                        )
                        .frame(width: proxy.size.width * clampedProgress)
                }
                .overlay {
                    Rectangle()
                        .stroke(FitnessXPStyle.phoneBevelDark, lineWidth: 1)
                }
            }
            .frame(height: 10)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Level progress")
            .accessibilityValue(progressAccessibilityValue)

            if snapshot.isAtMaximumLevel {
                Text("LEVEL 99 REACHED — XP CAN STILL ACCUMULATE IN THE LEDGER")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(FitnessXPStyle.muted)
            } else {
                HStack(spacing: 8) {
                    PhoneSkillXPFact(
                        label: "TOTAL XP",
                        value: PhoneSkillXPFormat.text(snapshot.totalXP)
                    )
                    PhoneSkillXPFact(
                        label: "NEXT LEVEL",
                        value: PhoneSkillXPFormat.text(nextLevelXP)
                    )
                    PhoneSkillXPFact(
                        label: "REMAINING",
                        value: snapshot.xpToNextLevel.map {
                            PhoneSkillXPFormat.text($0)
                        } ?? "—"
                    )
                }
            }
        }
        .padding(14)
        .stoneSurface(
            FitnessXPStyle.phoneWell,
            border: FitnessXPStyle.phoneBronze,
            cornerRadius: 4,
            seed: snapshot.skill.designSeed &+ 2_200
        )
    }

    private var xpLedger: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("XP LEDGER")
                .font(FitnessXPStyle.gameFont(size: 18))
                .foregroundStyle(FitnessXPStyle.cream)
                .padding(.bottom, 10)

            PhoneSkillLedgerRow(
                title: "Earned XP",
                explanation: "Scored from completed training",
                value: snapshot.earnedXP,
                colour: FitnessXPStyle.progress
            )

            Divider().overlay(FitnessXPStyle.phoneBronze.opacity(0.55))

            PhoneSkillLedgerRow(
                title: "Granted XP",
                explanation: "Lamps, bonuses and explicit awards",
                value: snapshot.grantedXP,
                colour: FitnessXPStyle.levelUp
            )

            Divider().overlay(FitnessXPStyle.phoneBronze.opacity(0.55))

            PhoneSkillLedgerRow(
                title: "Total XP",
                explanation: "The complete append-only balance",
                value: snapshot.totalXP,
                colour: FitnessXPStyle.figure,
                emphasised: true
            )
        }
        .padding(14)
        .stoneSurface(
            FitnessXPStyle.phoneRail,
            border: FitnessXPStyle.phoneBronze,
            cornerRadius: 4,
            seed: snapshot.skill.designSeed &+ 2_300
        )
        .accessibilityElement(children: .contain)
    }

    private var clampedProgress: Double {
        snapshot.isAtMaximumLevel ? 1 : min(max(snapshot.progress, 0), 1)
    }

    private var progressLabel: String {
        snapshot.isAtMaximumLevel
            ? "COMPLETE"
            : clampedProgress.formatted(.percent.precision(.fractionLength(0)))
    }

    private var progressAccessibilityValue: String {
        snapshot.isAtMaximumLevel
            ? "Maximum level reached"
            : "\(progressLabel) to level \(snapshot.level + 1)"
    }

    private var nextLevelXP: Int {
        LevelCurve.xp(
            forLevel: min(snapshot.level + 1, LevelCurve.maximumLevel)
        )
    }
}

private struct PhoneSkillXPFact: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 9, weight: .heavy))
                .tracking(0.45)
                .foregroundStyle(FitnessXPStyle.header)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Text(value)
                .font(FitnessXPStyle.gameFont(size: 17))
                .foregroundStyle(FitnessXPStyle.figure)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(
            FitnessXPStyle.inset,
            border: FitnessXPStyle.phoneBevelDark,
            cornerRadius: 2,
            seed: PhoneSkillXPFormat.seed(for: label)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(value) XP")
    }
}

private struct PhoneSkillLedgerRow: View {
    let title: String
    let explanation: String
    let value: Double
    let colour: Color
    var emphasised = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title.uppercased())
                    .font(FitnessXPStyle.gameFont(size: emphasised ? 17 : 15))
                    .foregroundStyle(emphasised ? FitnessXPStyle.cream : colour)

                Text(explanation)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(FitnessXPStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Text(PhoneSkillXPFormat.text(value))
                .font(FitnessXPStyle.gameFont(size: emphasised ? 21 : 18))
                .foregroundStyle(colour)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(title), \(PhoneSkillXPFormat.text(value)) XP. \(explanation)"
        )
    }
}

private enum PhoneSkillXPFormat {
    static func text(_ value: Double) -> String {
        guard value.isFinite else { return "—" }
        return max(0, value).formatted(
            .number
                .grouping(.automatic)
                .precision(.fractionLength(0...2))
        )
    }

    static func text(_ value: Int) -> String {
        max(0, value).formatted(.number.grouping(.automatic))
    }

    static func seed(for string: String) -> UInt64 {
        string.utf8.reduce(2_400) { value, byte in
            (value ^ UInt64(byte)) &* 1_099_511_628_211
        }
    }
}

#Preview("Skill detail") {
    NavigationStack {
        PhoneSkillDetailScreen(snapshot: PreviewSkillState.skills[0])
    }
}
