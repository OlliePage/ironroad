import SwiftUI

struct WatchSkillGridScreen: View {
    private let columns = [
        GridItem(.flexible(), spacing: 4),
        GridItem(.flexible(), spacing: 4)
    ]

    var body: some View {
        ZStack {
            FitnessXPStyle.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 6) {
                    header

                    LazyVGrid(columns: columns, spacing: 4) {
                        ForEach(PreviewSkillState.skills) { snapshot in
                            WatchSkillTile(snapshot: snapshot)
                        }
                    }
                    .padding(4)
                    .stoneSurface(
                        FitnessXPStyle.well,
                        border: FitnessXPStyle.edge,
                        cornerRadius: 4,
                        seed: 1_401
                    )

                    Text("PREVIEW DATA")
                        .font(FitnessXPStyle.gameFont(size: 11))
                        .foregroundStyle(FitnessXPStyle.subdued)
                        .padding(.vertical, 3)
                }
                .padding(.horizontal, 2)
            }
            .scrollIndicators(.hidden)
        }
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 5) {
            VStack(alignment: .leading, spacing: -2) {
                Text("TOTAL LEVEL")
                    .font(.system(size: 7, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(FitnessXPStyle.header)
                Text(PreviewSkillState.totalLevel, format: .number.grouping(.never))
                    .font(FitnessXPStyle.gameFont(size: 28))
                    .foregroundStyle(FitnessXPStyle.cream)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
            }

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: -1) {
                Text("FITNESS")
                    .font(.system(size: 7, weight: .bold))
                    .tracking(0.5)
                    .foregroundStyle(FitnessXPStyle.header)
                Text(PreviewSkillState.fitnessLevel, format: .number)
                    .font(FitnessXPStyle.gameFont(size: 22))
                    .foregroundStyle(FitnessXPStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .stoneSurface(
            FitnessXPStyle.frame,
            border: FitnessXPStyle.edge,
            cornerRadius: 6,
            seed: 1_400,
            shadow: true
        )
        .accessibilityElement(children: .combine)
    }
}

private struct WatchSkillTile: View {
    let snapshot: SkillSnapshot

    private var tileColour: Color {
        if snapshot.isDecaying { return FitnessXPStyle.decayingTile }
        if snapshot.isLagging { return FitnessXPStyle.laggingTile }
        return FitnessXPStyle.tile
    }

    private var progressColour: Color {
        if snapshot.isDecaying { return FitnessXPStyle.decay }
        if snapshot.isLagging { return FitnessXPStyle.lagging }
        return FitnessXPStyle.progress
    }

    var body: some View {
        VStack(spacing: 1) {
            HStack(spacing: 2) {
                PixelIcon(rows: snapshot.skill.pixelRows)
                    .frame(width: 23, height: 23)

                Spacer(minLength: 0)

                StackedLevel(level: snapshot.level, size: 17)
                    .frame(width: 32, height: 27)
            }

            HStack(spacing: 2) {
                Text(snapshot.skill.displayName.uppercased())
                    .font(.system(size: 6, weight: .bold))
                    .tracking(0.35)
                    .foregroundStyle(FitnessXPStyle.darkLabel)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)

                Spacer(minLength: 0)

                if let days = snapshot.decayDaysRemaining {
                    Text("▼\(days)d")
                        .font(FitnessXPStyle.gameFont(size: 9))
                        .foregroundStyle(FitnessXPStyle.decayText)
                        .shadow(color: .black, radius: 0, x: 1, y: 1)
                }
            }
        }
        .padding(.top, 4)
        .padding(.horizontal, 5)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, minHeight: 52, maxHeight: 52)
        .stoneSurface(
            tileColour,
            border: snapshot.isDecaying
                ? FitnessXPStyle.decay.opacity(0.55)
                : FitnessXPStyle.tileEdge,
            cornerRadius: 3,
            seed: snapshot.skill.designSeed &+ 1_500
        )
        .overlay(alignment: .bottom) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Rectangle().fill(.black.opacity(0.45))
                    Rectangle()
                        .fill(progressColour)
                        .frame(width: proxy.size.width * snapshot.progress)
                }
            }
            .frame(height: 2)
        }
        .overlay(alignment: .bottomTrailing) {
            if snapshot.hasPet {
                PixelIcon(rows: InterfacePixelArt.pet)
                    .frame(width: 9, height: 9)
                    .padding(.trailing, 3)
                    .padding(.bottom, 5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(snapshot.skill.displayName), level \(snapshot.level) of 99")
        .accessibilityValue("\(Int(snapshot.progress * 100)) per cent to next level")
    }
}

#if canImport(PreviewsMacros)
    #Preview("Apple Watch 46 mm") {
        WatchSkillGridScreen()
            .previewDevice(PreviewDevice(rawValue: "Apple Watch Series 10 (46mm)"))
    }
#endif
