import IronroadCore
import SwiftUI

// The four screens that show the game before asking for anything.

struct FirstRunGatePage: View {
    let next: () -> Void

    var body: some View { FirstRunEither { column } pad: { pad($0) } }

    private var column: some View {
        FirstRunPage(spacing: 14) {
            Spacer(minLength: 0)
            FirstRunHeading(FirstRunCopy.gateTitle, size: 70)
            FirstRunLine(FirstRunCopy.gateLine, size: 29)
            FirstRunEvenLines { FirstRunHeading(FirstRunCopy.gateShutTitle) }.padding(.top, 14)
            FirstRunEvenLines { FirstRunLine(FirstRunCopy.gateShutLine) }
            FirstRunPrimaryButton(FirstRunCopy.gateAction, action: next).padding(.top, 14)
        }
    }
}

/// Tapping the bar is a set, so the player raises the level themselves.
struct FirstRunLiftPage: View {
    @Binding var lift: FirstRunLift
    let next: () -> Void
    @State private(set) var drawing = 0
    @Environment(\.firstRunIsShort) private var isShort

    var body: some View {
        FirstRunEither { column } pad: { pad($0) }
            // The set being pressed, so that a tap in the very moment that one ends still starts the next.
            .task(id: lift.waiting > 0 ? lift.setsDone : nil) { await press() }
    }

    /// One press. One cut short by leaving the page starts again on return.
    private func press() async {
        guard lift.waiting > 0 else { return }
        for step in FirstRunLift.press {
            drawing = step.drawing
            do { try await Task.sleep(for: .milliseconds(step.milliseconds)) } catch { return }
        }
        drawing = 0
        withAnimation(.easeOut(duration: 0.35)) { lift.finishPress() }
    }

    private var column: some View {
        FirstRunPage(spacing: isShort ? 12 : 20) {
            FirstRunHeading(FirstRunCopy.liftTitle)
            bar {
                FirstRunBenchPress(size: isShort ? 164 : 214, drawing: drawing)
                    .frame(width: isShort ? 180 : 230, height: isShort ? 180 : 230)
                    .firstRunFrame()
            }
            marks(width: 62, height: 14, spacing: 12)
            FirstRunLine(lift.hint, colour: FirstRunPalette.line)
            chest(scale: 1, name: 22, level: 52)
            Spacer(minLength: 0)
            FirstRunPips(current: 0)
            FirstRunPrimaryButton(FirstRunCopy.next, action: next)
        }
        .overlay(alignment: .top) {
            if lift.isDone {
                FirstRunLevelUp(skill: .chest, level: lift.level)
                    .padding(.horizontal, 14)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
                    .containerIdentifier("phone.firstRun.levelUp.parchment")
            }
        }
    }

    /// The bar: each tap is a set.
    func bar(@ViewBuilder _ picture: () -> some View) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.35)) { lift.tap() }
        } label: { picture() }
            .buttonStyle(.plain)
            .accessibilityIdentifier("phone.firstRun.lift")
    }

    /// One mark for each set, green once it is done.
    func marks(width: CGFloat, height: CGFloat, spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            ForEach(0..<FirstRunLift.sets, id: \.self) { set in
                Rectangle()
                    .fill(set < lift.setsDone ? IronroadStyle.progress : IronroadStyle.frame)
                    .overlay { Rectangle().strokeBorder(FirstRunPalette.outline, lineWidth: 2) }
                    .frame(width: width, height: height)
            }
        }
    }

    /// Sizes are the iPhone's, times `scale`; an iPad says how large its words are.
    func chest(scale: CGFloat, icon: CGFloat = 80, name: CGFloat, level: CGFloat) -> some View {
        ZStack {
            SkillIcon(skill: .chest).frame(width: icon * scale, height: icon * scale)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .padding(.leading, 12 * scale).padding(.bottom, 22 * scale)
            Text(Skill.chest.displayName)
                .font(IronroadStyle.gameFont(size: name)).foregroundStyle(IronroadStyle.figure)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.trailing, 12 * scale).padding(.top, 8 * scale)
            Text("\(lift.level)")
                .font(IronroadStyle.gameFont(size: level)).foregroundStyle(IronroadStyle.figure)
                .contentTransition(.numericText())
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.trailing, 14 * scale).padding(.bottom, 16 * scale)
                .accessibilityIdentifier("phone.firstRun.level")
            FirstRunBar(progress: lift.progress, height: 5)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(8)
        }
        .frame(width: 214 * scale, height: 128 * scale)
        .background(IronroadStyle.skillStone)
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(lift.isDone ? IronroadStyle.figure : IronroadStyle.skillBevel, lineWidth: 3)
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

/// It dips under the thumb.
struct FirstRunBarPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.offset(y: configuration.isPressed ? 5 : 0)
    }
}

struct FirstRunLootPage: View {
    let next: () -> Void
    @State private var isOut = false
    @Environment(\.firstRunIsShort) private var isShort

    var body: some View {
        FirstRunEither { column } pad: { pad($0) }
            .onAppear { isOut = true }
    }

    private var column: some View {
        FirstRunPage(spacing: isShort ? 14 : 20) {
            FirstRunHeading(FirstRunCopy.lootTitle)
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 10) {
                loot("RoadwardenLampStandardIcon", FirstRunCopy.lootLamp, after: 0.1)
                loot("Item_bonus_xp_potion", FirstRunCopy.lootPotion, after: 0.3)
                loot("Item_fragment_iron_frame", FirstRunCopy.lootFragment, after: 0.5)
            }
            Image(LootCasketArt.open).resizable().scaledToFit().frame(maxWidth: isShort ? 250 : 310)
            Spacer(minLength: 0)
            FirstRunPips(current: 1)
            FirstRunPrimaryButton(FirstRunCopy.next, action: next)
        }
    }

    /// Each prize rises out of the casket in turn. `zoom` makes up for a
    /// painting that leaves room round its subject.
    func loot(_ picture: String, _ name: String, after delay: Double, size: CGFloat = 84, zoom: CGFloat = 1,
              words: CGFloat = 23, width: CGFloat = 104, rise: CGFloat = 190) -> some View {
        VStack(spacing: 8) {
            Image(picture).resizable().scaledToFit().frame(width: size * zoom, height: size * zoom)
                .frame(width: size, height: size)
            Text(name).font(IronroadStyle.gameFont(size: words)).foregroundStyle(IronroadStyle.figure)
                .lineLimit(1)
        }
        .frame(maxWidth: width)
        .scaleEffect(isOut ? 1 : 0.2)
        .offset(y: isOut ? 0 : rise)
        .animation(.easeOut(duration: 0.6).delay(delay), value: isOut)
    }
}

struct FirstRunRestPage: View {
    @Binding var hasSlept: Bool
    let next: () -> Void
    @Environment(\.firstRunIsShort) private var isShort

    private var energy: Int { hasSlept ? 100 : 18 }
    private var colour: Color { hasSlept ? IronroadStyle.progress : IronroadStyle.decayText }
    var feeling: String { hasSlept ? FirstRunCopy.restReady : FirstRunCopy.restWorn }

    var body: some View { FirstRunEither { column } pad: { pad($0) } }

    private var column: some View {
        FirstRunPage(spacing: isShort ? 10 : 22) {
            FirstRunHeading(FirstRunCopy.restTitle)
            Spacer(minLength: 0)
            ring(size: isShort ? 156 : 208, band: 18, boot: isShort ? 84 : 112)
                .padding(isShort ? 10 : 14)
            figure(size: 54)
            FirstRunLine(feeling, size: 26)
            sleep(width: 120, height: 104, moon: 60, words: 20)
            Spacer(minLength: 0)
            FirstRunPips(current: 2)
            FirstRunPrimaryButton(FirstRunCopy.next, action: next)
        }
    }

    /// The Energy left, round the boot. The band lies half inside `size` and half outside.
    func ring(size: CGFloat, band: CGFloat, boot: CGFloat) -> some View {
        ZStack {
            Circle().fill(IronroadStyle.inset)
            Circle().stroke(IronroadStyle.diaryBarEmpty, lineWidth: band)
            Circle().trim(from: 0, to: Double(energy) / 100)
                .stroke(colour, lineWidth: band)
                .rotationEffect(.degrees(-90))
            RecoveryEnergyBootIcon().frame(width: boot, height: boot)
        }
        .frame(width: size, height: size)
    }

    func figure(size: CGFloat) -> some View {
        Text("\(energy)")
            .font(IronroadStyle.gameFont(size: size)).foregroundStyle(colour)
            .contentTransition(.numericText())
            .accessibilityIdentifier("phone.firstRun.energy")
    }

    func sleep(width: CGFloat, height: CGFloat, moon: CGFloat, trim: CGFloat = 0, words: CGFloat) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 1)) { hasSlept.toggle() }
        } label: {
            VStack(spacing: 4) {
                RecoverySleepMoonIcon().frame(width: moon, height: moon).padding(-trim)
                Text(hasSlept ? FirstRunCopy.restAgain : FirstRunCopy.restSleep)
                    .font(IronroadStyle.gameFont(size: words)).foregroundStyle(IronroadStyle.cream)
            }
            .frame(width: width, height: height)
            .firstRunFrame()
        }
        .buttonStyle(FirstRunBarPress())
        .accessibilityIdentifier("phone.firstRun.sleep")
    }
}
