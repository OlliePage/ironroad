import SwiftUI

struct PhoneSkillGridScreen: View {
    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 10),
        count: 3
    )

    var body: some View {
        NavigationStack {
            ZStack {
                FitnessXPStyle.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 18) {
                        title
                        headline

                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(PreviewSkillState.skills) { snapshot in
                                PhoneSkillTile(snapshot: snapshot)
                            }
                        }

                        Text("PREVIEW DATA")
                            .font(.caption2.weight(.semibold))
                            .tracking(1.6)
                            .foregroundStyle(FitnessXPStyle.secondaryText)
                            .padding(.vertical, 10)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                }
                .scrollIndicators(.hidden)
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .tint(FitnessXPStyle.accent)
    }

    private var title: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("FITNESS XP")
                    .font(.system(size: 14, weight: .black, design: .rounded))
                    .tracking(2.2)
                Text("Training, translated.")
                    .font(.subheadline)
                    .foregroundStyle(FitnessXPStyle.secondaryText)
            }
            Spacer()
            Image(systemName: "figure.strengthtraining.traditional")
                .font(.title3.weight(.semibold))
                .foregroundStyle(FitnessXPStyle.accent)
        }
    }

    private var headline: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("TOTAL LEVEL")
                    .font(.caption2.weight(.bold))
                    .tracking(1.4)
                    .foregroundStyle(FitnessXPStyle.secondaryText)
                Text(PreviewSkillState.totalLevel, format: .number.grouping(.never))
                    .font(.system(size: 52, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: 4) {
                Text("FITNESS")
                    .font(.caption2.weight(.bold))
                    .tracking(1.4)
                    .foregroundStyle(FitnessXPStyle.secondaryText)
                Text(PreviewSkillState.fitnessLevel, format: .number)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(FitnessXPStyle.accent)
            }
            .padding(.bottom, 5)
        }
        .padding(18)
        .background(FitnessXPStyle.tile, in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .stroke(FitnessXPStyle.tileBorder, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PhoneSkillTile: View {
    let snapshot: SkillSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.10), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: snapshot.progress)
                        .stroke(
                            snapshot.isDecaying ? FitnessXPStyle.decay : FitnessXPStyle.accent,
                            style: StrokeStyle(lineWidth: 3, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                    Image(systemName: snapshot.skill.previewSymbolName)
                        .font(.system(size: 14, weight: .semibold))
                }
                .frame(width: 36, height: 36)

                Spacer()

                if snapshot.isDecaying {
                    Image(systemName: "arrow.down.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(FitnessXPStyle.decay)
                        .accessibilityLabel("Decaying")
                }
            }

            Spacer(minLength: 12)

            Text(snapshot.level, format: .number)
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .monospacedDigit()

            Text(snapshot.skill.displayName.uppercased())
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(FitnessXPStyle.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 126, alignment: .leading)
        .background(FitnessXPStyle.tile, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .stroke(FitnessXPStyle.tileBorder, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(snapshot.skill.displayName), level \(snapshot.level)")
        .accessibilityValue("\(Int(snapshot.progress * 100)) per cent to next level")
    }
}

#Preview("iPhone 17 Pro") {
    PhoneSkillGridScreen()
        .previewDevice(PreviewDevice(rawValue: "iPhone 17 Pro"))
}
