import IronroadCore
import SwiftUI

/// The three speeds, and what the chosen one does to a skill of the player's
/// own. The iPhone's page and the iPad's pane both draw it.
struct FadingSpeedChoices: View {
    @ObservedObject var store: PhoneFadingSpeedStore
    @ObservedObject var skills: SkillGridViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(SkillDecay.Speed.allCases, id: \.self) { speed in
                choice(speed)
            }
            if let example, let speed = store.speed {
                FadingOutlookCard(outlook: FadingOutlook(skill: example.skill, bestXP: example.bestXP, speed: speed))
            }
            IronroadStyle.numberText(note, size: 17)
                .foregroundStyle(store.errorMessage == nil ? IronroadStyle.muted : IronroadStyle.decayText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.top, 2)
                .accessibilityIdentifier("settings.fading-speed.note")
        }
    }

    private var note: String {
        store.errorMessage ?? (store.isLastKnown ? SettingsCopy.lastKnownSpeed : SettingsCopy.fadingSpeedStarts)
    }

    private var example: (skill: Skill, bestXP: Double)? {
        guard skills.acceptedRead != nil else { return nil }
        return FadingOutlook.example(bestXP: Dictionary(skills.snapshots.map { ($0.skill, $0.earnedXP + $0.grantedXP) },
                                                        uniquingKeysWith: { first, _ in first }))
    }

    private func choice(_ speed: SkillDecay.Speed) -> some View {
        let isChosen = store.speed == speed
        return Button {
            Task { if await store.choose(speed) { await skills.refresh() } }
        } label: {
            HStack(spacing: 12) {
                SkillIcon(skill: example?.skill ?? .chest).frame(width: 42, height: 42)
                    .frame(width: 66, height: 52)
                    .background { Image(Self.stone(speed)).resizable().interpolation(.none) }
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                VStack(alignment: .leading, spacing: 0) {
                    Text(SettingsCopy.fadingName(speed).uppercased()).font(IronroadStyle.gameFont(size: 24))
                        .foregroundStyle(IronroadStyle.figure)
                        .lineLimit(1)
                    IronroadStyle.numberText(SettingsCopy.fadingRule(speed), size: 18)
                        .foregroundStyle(IronroadStyle.cream)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                FadingSpeedTick(isOn: isChosen)
            }
            .padding(.leading, 6).padding(.trailing, 12)
            .frame(height: 66)
            .background(isChosen ? Color(hex: 0x4A3B22) : Color(hex: 0x2B2218), in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(isChosen ? IronroadStyle.figure : Color(hex: 0x6D5A38), lineWidth: 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(store.choosing != nil)
        .accessibilityIdentifier("settings.fading-speed.\(speed.rawValue)" + (isChosen ? ".chosen" : ""))
    }

    /// Plain, cracked and badly cracked: how the same weeks off would look.
    private static func stone(_ speed: SkillDecay.Speed) -> String {
        switch speed {
        case .easy: "FadingStone00"
        case .normal: "FadingStone10"
        case .hard: "FadingStone22"
        }
    }
}

private struct FadingSpeedTick: View {
    let isOn: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(isOn ? IronroadStyle.figure : Color(hex: 0x1B0D0A))
            .strokeBorder(isOn ? IronroadStyle.figure : Color(hex: 0x8A5040), lineWidth: 1)
            .overlay {
                if isOn {
                    PixelIcon(rows: [
                        ".........",
                        ".......kk",
                        "......kkk",
                        "k....kkk.",
                        "kk..kkk..",
                        "kkkkkk...",
                        ".kkkk....",
                        "..kk.....",
                        "........."
                    ]).frame(width: 18, height: 18)
                }
            }
            .frame(width: 32, height: 32)
    }
}

/// Twelve weeks without training, drawn as the steps the level falls by.
struct FadingOutlookCard: View {
    let outlook: FadingOutlook

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                SkillIcon(skill: outlook.skill).frame(width: 26, height: 26)
                Text(SettingsCopy.noTraining(outlook.skill)).font(IronroadStyle.gameFont(size: 18))
                    .foregroundStyle(IronroadStyle.cream)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            Canvas { context, size in
                let top: CGFloat = 8, fall = CGFloat(max(1, outlook.best - outlook.lowest + 1))
                func point(_ day: Double, _ level: Int) -> CGPoint {
                    CGPoint(x: day / FadingOutlook.days * size.width,
                            y: top + CGFloat(outlook.best - level) / fall * (size.height - top))
                }
                var line = Path()
                line.move(to: point(0, outlook.best))
                for step in outlook.steps.dropFirst() {
                    line.addLine(to: CGPoint(x: point(step.day, step.level).x, y: line.currentPoint?.y ?? top))
                    line.addLine(to: point(step.day, step.level))
                }
                line.addLine(to: CGPoint(x: size.width, y: line.currentPoint?.y ?? top))
                var under = line
                under.addLine(to: CGPoint(x: size.width, y: size.height))
                under.addLine(to: CGPoint(x: 0, y: size.height))
                under.closeSubpath()
                var best = Path()
                best.move(to: CGPoint(x: 0, y: top))
                best.addLine(to: CGPoint(x: size.width, y: top))
                context.stroke(best, with: .color(Color(hex: 0xC89A4A)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 4]))
                context.fill(under, with: .color(IronroadStyle.decay.opacity(0.22)))
                context.stroke(line, with: .color(Color(hex: 0xFF5A45)), lineWidth: 4)
            }
            .frame(height: 84)
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(zip(levels, SettingsCopy.fadingColumns).enumerated()), id: \.offset) { index, column in
                    if index > 0 { Spacer(minLength: 0) }
                    VStack(alignment: index == 0 ? .leading : index == 3 ? .trailing : .center, spacing: 2) {
                        Text(String(column.0)).font(IronroadStyle.gameFont(size: 28))
                            .foregroundStyle(column.0 < outlook.best ? IronroadStyle.fadedLevel : IronroadStyle.figure)
                            .shadow(color: .black, radius: 0, x: 1, y: 1)
                            .accessibilityIdentifier("settings.fading-speed.level.\(index)")
                        IronroadStyle.numberText(column.1, size: 16).foregroundStyle(IronroadStyle.muted)
                    }
                }
            }
            .padding(.top, 7)
            .overlay(alignment: .top) { Rectangle().fill(Color(hex: 0x6D5A38)).frame(height: 2) }
        }
        .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 6)
        .background(Color(hex: 0x2B2218), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hex: 0x6D5A38), lineWidth: 2))
    }

    private var levels: [Int] { [0, 14, 28, 84].map(outlook.level(afterDays:)) }
}

/// The iPhone's own page.
struct PhoneFadingSpeedScreen: View {
    let store: PhoneFadingSpeedStore
    let skills: SkillGridViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { dismiss() } label: {
                    Label("Back", systemImage: "chevron.left")
                        .font(IronroadStyle.gameFont(size: 18))
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("phone.panel.back")
                IronroadStyle.numberText(SettingsCopy.fadingHeading, size: 21).lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(IronroadStyle.figure)
            .padding(.horizontal, 14)
            ScrollView {
                FadingSpeedChoices(store: store, skills: skills)
                    .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 14)
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { PhoneDestinationBackground() }
        .toolbar(.hidden, for: .navigationBar)
        .preference(key: PhoneShellNavigationDepthPreferenceKey.self, value: PhoneShellNavigationDepth.firstPush)
        .containerIdentifier("phone.settings.fading-speed.screen")
        .task { await store.refresh() }
    }
}

/// Settings' own row, which names the speed as it stands.
struct SettingsFadingSpeedRow<Row: View>: View {
    @ObservedObject var store: PhoneFadingSpeedStore
    @ViewBuilder let row: (String) -> Row

    var body: some View { row(SettingsCopy.fadingDetail(store.speed)) }
}
