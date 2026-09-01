import FitnessXPCore
import SwiftUI

struct PhoneSkillGridScreen: View {
    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 4),
        count: 3
    )

    var body: some View {
        ZStack {
            FitnessXPStyle.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 0) {
                    header
                    skillPanel

                    Text("PREVIEW DATA · STORE NOT CONNECTED")
                        .font(FitnessXPStyle.gameFont(size: 15))
                        .foregroundStyle(FitnessXPStyle.subdued)
                        .padding(.top, 14)
                        .padding(.bottom, 10)
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
            }
            .scrollIndicators(.hidden)
        }
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("FITNESS XP")
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(FitnessXPStyle.header)

            Spacer()

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("Fitness level:")
                    .foregroundStyle(FitnessXPStyle.muted)
                Text(PreviewSkillState.fitnessLevel, format: .number)
                    .foregroundStyle(FitnessXPStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
            }
            .font(FitnessXPStyle.gameFont(size: 19))
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private var skillPanel: some View {
        VStack(spacing: 8) {
            tabStrip

            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(PreviewSkillState.skills) { snapshot in
                    PhoneSkillTile(snapshot: snapshot)
                }
            }
            .padding(5)
            .stoneSurface(
                FitnessXPStyle.well,
                border: FitnessXPStyle.edge,
                cornerRadius: 4,
                seed: 701
            )

            totalLevelBanner
        }
        .padding(9)
        .stoneSurface(
            FitnessXPStyle.frame,
            border: FitnessXPStyle.edge,
            cornerRadius: 8,
            seed: 700,
            shadow: true
        )
        .overlay { CornerStuds() }
    }

    private var tabStrip: some View {
        HStack(spacing: 4) {
            StoneTab(rows: InterfacePixelArt.fist, isSelected: true, seed: 710)
            StoneTab(rows: InterfacePixelArt.pack, isSelected: false, seed: 711)
            StoneTab(rows: Skill.endurance.pixelRows, isSelected: false, seed: 712)

            Spacer(minLength: 4)

            Text("skills · log · trends")
                .font(FitnessXPStyle.gameFont(size: 15))
                .foregroundStyle(FitnessXPStyle.subdued)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.trailing, 4)
        }
        .padding(.horizontal, 2)
        .padding(.top, 2)
    }

    private var totalLevelBanner: some View {
        HStack(spacing: 5) {
            Text("Total level:")
                .foregroundStyle(FitnessXPStyle.figure)
            Text(PreviewSkillState.totalLevel, format: .number.grouping(.never))
                .foregroundStyle(FitnessXPStyle.cream)
        }
        .font(FitnessXPStyle.gameFont(size: 22))
        .shadow(color: .black, radius: 0, x: 1, y: 1)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 5)
        .background(FitnessXPStyle.inset, in: RoundedRectangle(cornerRadius: 4))
        .overlay {
            RoundedRectangle(cornerRadius: 4)
                .stroke(.black, lineWidth: 1)
                .padding(0.5)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct StoneTab: View {
    let rows: [String]
    let isSelected: Bool
    let seed: UInt64

    var body: some View {
        PixelIcon(rows: rows)
            .frame(width: 18, height: 18)
            .frame(width: 46, height: 34)
            .stoneSurface(
                isSelected ? FitnessXPStyle.selectedTile : FitnessXPStyle.tile,
                cornerRadius: 3,
                seed: seed
            )
    }
}

private struct CornerStuds: View {
    var body: some View {
        GeometryReader { proxy in
            let inset: CGFloat = 3
            let size: CGFloat = 9
            let right = proxy.size.width - inset - size
            let bottom = proxy.size.height - inset - size

            ForEach(
                Array([
                    CGPoint(x: inset, y: inset),
                    CGPoint(x: right, y: inset),
                    CGPoint(x: inset, y: bottom),
                    CGPoint(x: right, y: bottom)
                ].enumerated()),
                id: \.offset
            ) { _, point in
                Rectangle()
                    .fill(Color(red: 0.33, green: 0.31, blue: 0.25))
                    .overlay { Rectangle().stroke(FitnessXPStyle.edge, lineWidth: 1) }
                    .overlay {
                        Rectangle()
                            .stroke(.white.opacity(0.18), lineWidth: 1)
                            .padding(1)
                    }
                    .frame(width: size, height: size)
                    .position(x: point.x + size / 2, y: point.y + size / 2)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct PhoneSkillTile: View {
    let snapshot: SkillSnapshot

    private var tileColour: Color {
        if snapshot.isDecaying { return FitnessXPStyle.decayingTile }
        if snapshot.isLagging { return FitnessXPStyle.laggingTile }
        return FitnessXPStyle.tile
    }

    private var borderColour: Color {
        snapshot.isDecaying ? FitnessXPStyle.decay.opacity(0.55) : FitnessXPStyle.tileEdge
    }

    private var progressColour: Color {
        if snapshot.isDecaying { return FitnessXPStyle.decay }
        if snapshot.isLagging { return FitnessXPStyle.lagging }
        return FitnessXPStyle.progress
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                PixelIcon(rows: snapshot.skill.pixelRows)
                    .frame(width: 30, height: 30)

                Spacer(minLength: 3)

                StackedLevel(level: snapshot.level, size: 24)
                    .frame(width: 44, height: 38)
            }

            Spacer(minLength: 0)

            HStack(spacing: 3) {
                Text(snapshot.skill.displayName.uppercased())
                    .font(.system(size: 7, weight: .bold))
                    .tracking(0.63)
                    .foregroundStyle(FitnessXPStyle.darkLabel)
                    .shadow(color: .white.opacity(0.16), radius: 0, y: 1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)

                Spacer(minLength: 0)

                if let days = snapshot.decayDaysRemaining {
                    Text("▼ \(days)d")
                        .foregroundStyle(FitnessXPStyle.decayText)
                } else if snapshot.isLagging {
                    Text("1.5×")
                        .foregroundStyle(FitnessXPStyle.lagging)
                }
            }
            .font(FitnessXPStyle.gameFont(size: 13))
            .shadow(color: .black, radius: 0, x: 1, y: 1)
        }
        .padding(.top, 7)
        .padding(.horizontal, 8)
        .padding(.bottom, 9)
        .frame(maxWidth: .infinity, minHeight: 78, maxHeight: 78)
        .stoneSurface(
            tileColour,
            border: borderColour,
            cornerRadius: 3,
            seed: snapshot.skill.designSeed &+ 900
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
                    .frame(width: 12, height: 12)
                    .padding(.trailing, 4)
                    .padding(.bottom, 8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(snapshot.skill.displayName), level \(snapshot.level) of 99")
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: String {
        var parts = ["\(Int(snapshot.progress * 100)) per cent to next level"]
        if let days = snapshot.decayDaysRemaining {
            parts.append("decaying in \(days) days")
        }
        if snapshot.hasPet { parts.append("pet obtained") }
        return parts.joined(separator: ", ")
    }
}

#if canImport(PreviewsMacros)
    #Preview("iPhone 17 Pro") {
        PhoneSkillGridScreen()
            .previewDevice(PreviewDevice(rawValue: "iPhone 17 Pro"))
    }
#endif
