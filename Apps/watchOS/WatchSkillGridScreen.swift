import SwiftUI

struct WatchSkillGridScreen: View {
    private let columns = [
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6)
    ]

    var body: some View {
        ZStack {
            FitnessXPStyle.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 10) {
                    header

                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(PreviewSkillState.skills) { snapshot in
                            WatchSkillTile(snapshot: snapshot)
                        }
                    }
                }
                .padding(.horizontal, 2)
            }
            .scrollIndicators(.hidden)
        }
        .tint(FitnessXPStyle.accent)
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                Text("TOTAL")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(FitnessXPStyle.secondaryText)
                Text(PreviewSkillState.totalLevel, format: .number.grouping(.never))
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 0) {
                Text("FITNESS")
                    .font(.system(size: 8, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(FitnessXPStyle.secondaryText)
                Text(PreviewSkillState.fitnessLevel, format: .number)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(FitnessXPStyle.accent)
            }
        }
        .padding(.horizontal, 5)
        .accessibilityElement(children: .combine)
    }
}

private struct WatchSkillTile: View {
    let snapshot: SkillSnapshot

    var body: some View {
        VStack(spacing: 3) {
            HStack {
                Image(systemName: snapshot.skill.previewSymbolName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(snapshot.isDecaying ? FitnessXPStyle.decay : .white)
                Spacer(minLength: 2)
                Text(snapshot.level, format: .number)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }

            Text(snapshot.skill.displayName.uppercased())
                .font(.system(size: 8, weight: .bold, design: .rounded))
                .tracking(0.4)
                .foregroundStyle(FitnessXPStyle.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .frame(maxWidth: .infinity, alignment: .leading)

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.10))
                    Capsule()
                        .fill(snapshot.isDecaying ? FitnessXPStyle.decay : FitnessXPStyle.accent)
                        .frame(width: proxy.size.width * snapshot.progress)
                }
            }
            .frame(height: 3)
        }
        .padding(7)
        .frame(maxWidth: .infinity, minHeight: 68)
        .background(FitnessXPStyle.tile, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(FitnessXPStyle.tileBorder, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(snapshot.skill.displayName), level \(snapshot.level)")
    }
}

#Preview("Apple Watch 46 mm") {
    WatchSkillGridScreen()
        .previewDevice(PreviewDevice(rawValue: "Apple Watch Series 10 (46mm)"))
}
