import FitnessXPCore
import SwiftUI

struct PhoneSkillGridScreen: View {
    @ObservedObject var viewModel: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var equipmentModel: PhoneEquipmentViewModel
    var xpFinalizationRevision = 0
    var openWornEquipment: () -> Void = {}

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 3),
        count: 3
    )

    var body: some View {
        ZStack {
            FitnessXPStyle.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 10) {
                    skillPanel
                    PhoneAdventurerSummaryCard(
                        totalLevel: viewModel.hasLoadedOnce ? viewModel.totalLevel : nil,
                        fitnessLevel: viewModel.hasLoadedOnce ? viewModel.fitnessLevel : nil,
                        skillCount: viewModel.snapshots.count,
                        equippedWeapon: equipmentModel.equippedWeapon,
                        openWornEquipment: openWornEquipment
                    )
                    statusLine
                }
                .frame(maxWidth: 430)
                .padding(.horizontal, 4)
                .padding(.top, 2)
                .padding(.bottom, 8)
            }
            .scrollIndicators(.hidden)
            .refreshable { await viewModel.refresh() }
        }
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("phone.skills.screen")
    }

    private var skillPanel: some View {
        skillGrid
        .shadow(color: .black.opacity(0.72), radius: 12, y: 8)
    }

    private var skillGrid: some View {
        LazyVGrid(columns: columns, spacing: 3) {
            ForEach(viewModel.snapshots) { snapshot in
                NavigationLink {
                    PhoneSkillDetailScreen(
                        snapshot: snapshot,
                        skillGridViewModel: viewModel,
                        settings: settings,
                        xpFinalizationRevision: xpFinalizationRevision
                    )
                    .phoneShellNavigationDepth(
                        PhoneShellNavigationDepth.firstPush
                    )
                } label: {
                    PhoneSkillTile(snapshot: snapshot)
                }
                .buttonStyle(.plain)
                .accessibilityHint(
                    "Opens \(snapshot.skill.displayName) progress and XP ledger"
                )
                .accessibilityIdentifier(
                    "phone.skills.\(snapshot.skill.rawValue)"
                )
            }
        }
        .padding(5)
        .background(FitnessXPStyle.skillCanvas)
        .overlay {
            PhoneSkillLatticeJunctions()
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var statusLine: some View {
        if let message = statusMessage {
            Text(message)
                .font(FitnessXPStyle.gameFont(size: 15))
                .foregroundStyle(FitnessXPStyle.muted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .stoneSurface(
                    FitnessXPStyle.inset,
                    border: FitnessXPStyle.skillBevelShade,
                    cornerRadius: 3,
                    seed: 799
                )
                .padding(.bottom, 6)
        }
    }

    private var statusMessage: String? {
        if let errorMessage = viewModel.errorMessage {
            return errorMessage.uppercased()
        }
        if viewModel.isLoading && !viewModel.hasLoadedOnce {
            return "LOADING..."
        }
        if !viewModel.hasLoadedOnce {
            return "NOT CONNECTED · OPEN SETTINGS"
        }
        return nil
    }
}

private struct PhoneSkillLatticeJunctions: View {
    private let columnCount = 3
    private let rowCount = 5
    private let tileHeight: CGFloat = 90
    private let spacing: CGFloat = 3
    private let padding: CGFloat = 5

    var body: some View {
        Canvas { context, size in
            let usableWidth = size.width - padding * 2
            let tileWidth = (usableWidth - spacing * CGFloat(columnCount - 1))
                / CGFloat(columnCount)

            for row in 1..<rowCount {
                let y = padding
                    + CGFloat(row) * tileHeight
                    + (CGFloat(row) - 0.5) * spacing

                for column in 1..<columnCount {
                    let x = padding
                        + CGFloat(column) * tileWidth
                        + (CGFloat(column) - 0.5) * spacing
                    let rect = CGRect(x: x - 4.5, y: y - 4.5, width: 9, height: 9)
                    let junction = Path(ellipseIn: rect)
                    context.fill(junction, with: .color(FitnessXPStyle.skillCanvas))
                    context.stroke(
                        junction,
                        with: .color(FitnessXPStyle.skillBevelShade),
                        lineWidth: 1.2
                    )
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct PhoneSkillTile: View {
    let snapshot: SkillSnapshot

    private var tileColour: Color {
        return FitnessXPStyle.skillStone
    }

    private var progressColour: Color {
        if snapshot.isDecaying { return FitnessXPStyle.decay }
        return FitnessXPStyle.phoneProgress
    }

    var body: some View {
        ZStack(alignment: .leading) {
            SkillIcon(skill: snapshot.skill)
                .frame(width: 62, height: 68)
                .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 0) {
                Text(snapshot.skill.displayName)
                    .font(FitnessXPStyle.gameFont(size: 13))
                    .foregroundStyle(FitnessXPStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .allowsTightening(true)
                    .frame(maxWidth: 66, alignment: .trailing)

                Spacer(minLength: 0)

                HStack(alignment: .bottom, spacing: 1) {
                    if let days = snapshot.decayDaysRemaining {
                        Text("v\(days)d")
                            .font(FitnessXPStyle.gameFont(size: 9))
                            .foregroundStyle(FitnessXPStyle.decayText)
                            .shadow(color: .black, radius: 0, x: 1, y: 1)
                    }

                    StackedLevel(level: snapshot.level, size: 18)
                        .frame(width: 40, height: 36)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        }
        .padding(.top, 6)
        .padding(.horizontal, 5)
        .padding(.bottom, 7)
        .frame(maxWidth: .infinity, minHeight: 90, maxHeight: 90)
        .skillTileSurface(
            colour: tileColour,
            seed: snapshot.skill.designSeed &+ 900,
            cornerCut: 6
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
            .frame(height: 2.5)
            .padding(.horizontal, 4)
            .padding(.bottom, 4)
        }
        .overlay(alignment: .bottomTrailing) {
            if snapshot.hasPet {
                PixelIcon(rows: InterfacePixelArt.pet)
                    .frame(width: 14, height: 14)
                    .padding(.trailing, 6)
                    .padding(.bottom, 18)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(snapshot.skill.displayName), level \(snapshot.level) of 99")
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: String {
        if snapshot.level >= LevelCurve.maximumLevel {
            return "maximum level"
        }
        var parts = ["\(Int(snapshot.progress * 100)) per cent to next level"]
        if let days = snapshot.decayDaysRemaining {
            parts.append("decaying in \(days) days")
        }
        if snapshot.hasPet { parts.append("pet obtained") }
        return parts.joined(separator: ", ")
    }
}

private extension View {
    func phoneBevel(cornerRadius: CGFloat, inset: Bool = false) -> some View {
        overlay {
            PhoneBevel(cornerRadius: cornerRadius, inset: inset)
        }
    }

    func hardInsetSurface(
        cornerCut: CGFloat,
        colour: Color = FitnessXPStyle.phoneWell
    ) -> some View {
        background {
            ChamferedTile(cornerCut: cornerCut)
                .fill(colour)
        }
        .overlay {
            ChamferedTile(cornerCut: cornerCut)
                .stroke(FitnessXPStyle.phoneBevelDark, lineWidth: 2)
        }
        .overlay {
            ChamferedTile(cornerCut: cornerCut)
                .inset(by: 2)
                .stroke(FitnessXPStyle.phoneTileInset.opacity(0.58), lineWidth: 1)
        }
    }

    func carvedTabSurface(colour: Color, seed: UInt64) -> some View {
        background {
            ChamferedTile(cornerCut: 5)
                .fill(colour)
                .overlay {
                    LatticeGrain(seed: seed)
                        .clipShape(ChamferedTile(cornerCut: 5))
                }
        }
        .overlay {
            ChamferedTile(cornerCut: 5)
                .stroke(FitnessXPStyle.phoneBevelDark, lineWidth: 1.5)
        }
        .overlay {
            ChamferedTile(cornerCut: 5)
                .inset(by: 1.5)
                .stroke(FitnessXPStyle.phoneTileInset.opacity(0.58), lineWidth: 1)
        }
    }
}

private struct ChamferedTile: InsettableShape {
    let cornerCut: CGFloat
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let bounds = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard bounds.width > 0, bounds.height > 0 else { return Path() }
        let cut = min(
            max(0, cornerCut - insetAmount * 0.35),
            min(bounds.width, bounds.height) / 2
        )

        return Path { path in
            path.move(to: CGPoint(x: bounds.minX + cut, y: bounds.minY))
            path.addLine(to: CGPoint(x: bounds.maxX - cut, y: bounds.minY))
            path.addLine(to: CGPoint(x: bounds.maxX, y: bounds.minY + cut))
            path.addLine(to: CGPoint(x: bounds.maxX, y: bounds.maxY - cut))
            path.addLine(to: CGPoint(x: bounds.maxX - cut, y: bounds.maxY))
            path.addLine(to: CGPoint(x: bounds.minX + cut, y: bounds.maxY))
            path.addLine(to: CGPoint(x: bounds.minX, y: bounds.maxY - cut))
            path.addLine(to: CGPoint(x: bounds.minX, y: bounds.minY + cut))
            path.closeSubpath()
        }
    }

    func inset(by amount: CGFloat) -> ChamferedTile {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}

private struct LatticeGrain: View {
    let seed: UInt64

    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: true) { context, size in
            var random = LatticeRandom(seed: seed)
            let count = max(18, Int(size.width * size.height / 210))

            for index in 0..<count {
                let point = CGPoint(x: random.unit * size.width, y: random.unit * size.height)
                let colour = index.isMultiple(of: 3)
                    ? Color.white.opacity(0.045)
                    : Color.black.opacity(0.065)
                context.fill(
                    Path(CGRect(x: point.x, y: point.y, width: 1, height: 1)),
                    with: .color(colour)
                )
            }
        }
        .allowsHitTesting(false)
    }
}

private struct LatticeRandom {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    var unit: Double {
        mutating get {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 11) / Double(1 << 53)
        }
    }
}

private struct CarvedPanelFrame: View {
    var body: some View {
        GeometryReader { proxy in
            let shape = ChamferedTile(cornerCut: 9)

            ZStack {
                shape
                    .fill(FitnessXPStyle.phoneFrame)
                    .overlay {
                        LatticeGrain(seed: 700)
                            .clipShape(shape)
                    }

                shape
                    .stroke(FitnessXPStyle.phoneBevelDark, lineWidth: 4)

                shape
                    .inset(by: 1.5)
                    .stroke(FitnessXPStyle.phoneBevelLight.opacity(0.82), lineWidth: 1)

                shape
                    .inset(by: 3.5)
                    .stroke(FitnessXPStyle.phoneBronze.opacity(0.72), lineWidth: 1)

                shape
                    .inset(by: 5)
                    .stroke(FitnessXPStyle.phoneBevelDark.opacity(0.95), lineWidth: 2)

                Path { path in
                    path.move(to: CGPoint(x: 7, y: proxy.size.height - 7))
                    path.addLine(to: CGPoint(x: 7, y: 7))
                    path.addLine(to: CGPoint(x: proxy.size.width - 7, y: 7))
                }
                .stroke(FitnessXPStyle.phoneBevelLight.opacity(0.34), lineWidth: 1)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct CarvedSidePillar: View {
    var isTrailing = false

    var body: some View {
        GeometryReader { proxy in
            let colours: [Color] = isTrailing
                ? [
                    FitnessXPStyle.phoneBevelDark,
                    FitnessXPStyle.phoneFrame,
                    FitnessXPStyle.phoneBevelLight.opacity(0.64),
                    FitnessXPStyle.phoneBevelDark
                ]
                : [
                    FitnessXPStyle.phoneBevelDark,
                    FitnessXPStyle.phoneBevelLight.opacity(0.64),
                    FitnessXPStyle.phoneFrame,
                    FitnessXPStyle.phoneBevelDark
                ]

            Rectangle()
                .fill(
                    LinearGradient(
                        colors: colours,
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .overlay {
                    GeometryReader { inner in
                        let grooveCount = max(1, Int(inner.size.height / 46))

                        ForEach(0...grooveCount, id: \.self) { groove in
                            let y = min(CGFloat(groove) * 46, inner.size.height - 1)

                            Rectangle()
                                .fill(FitnessXPStyle.phoneBevelDark.opacity(0.9))
                                .frame(height: 1)
                                .position(x: inner.size.width / 2, y: y)

                            Rectangle()
                                .fill(FitnessXPStyle.phoneBevelLight.opacity(0.32))
                                .frame(height: 1)
                                .position(x: inner.size.width / 2, y: y + 1)
                        }
                    }
                }
                .overlay {
                    Rectangle()
                        .stroke(FitnessXPStyle.phoneBevelDark, lineWidth: 1)
                }
                .overlay(alignment: isTrailing ? .leading : .trailing) {
                    Rectangle()
                        .fill(FitnessXPStyle.phoneBevelLight.opacity(0.28))
                        .frame(width: 1)
                        .padding(.vertical, 1)
                }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct PhoneBevel: View {
    let cornerRadius: CGFloat
    let inset: Bool

    var body: some View {
        GeometryReader { proxy in
            let light = inset
                ? FitnessXPStyle.phoneBevelDark
                : FitnessXPStyle.phoneBevelLight
            let dark = inset
                ? FitnessXPStyle.phoneBevelLight.opacity(0.65)
                : FitnessXPStyle.phoneBevelDark
            let width = proxy.size.width
            let height = proxy.size.height

            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 1, y: height - 1))
                    path.addLine(to: CGPoint(x: 1, y: 1))
                    path.addLine(to: CGPoint(x: width - 1, y: 1))
                }
                .stroke(light, lineWidth: 1)

                Path { path in
                    path.move(to: CGPoint(x: width - 1, y: 1))
                    path.addLine(to: CGPoint(x: width - 1, y: height - 1))
                    path.addLine(to: CGPoint(x: 1, y: height - 1))
                }
                .stroke(dark, lineWidth: 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#if canImport(PreviewsMacros)
    #Preview("iPhone 17 Pro") {
        PhoneSkillGridScreen(
            viewModel: .preview(),
            settings: .preview(),
            equipmentModel: .preview()
        )
            .previewDevice(PreviewDevice(rawValue: "iPhone 17 Pro"))
    }
#endif
