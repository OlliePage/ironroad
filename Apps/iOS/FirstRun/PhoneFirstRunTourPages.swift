import IronroadCore
import SwiftUI

// The four screens that show the game before asking for anything.

struct FirstRunGatePage: View {
    let next: () -> Void

    var body: some View {
        FirstRunPage(spacing: 14) {
            Spacer(minLength: 0)
            FirstRunHeading(FirstRunCopy.gateTitle, size: 70)
            FirstRunLine(FirstRunCopy.gateLine, size: 29)
            FirstRunPrimaryButton(FirstRunCopy.gateAction, action: next).padding(.top, 14)
        }
    }
}

/// Tapping the bar is a set, so the player raises the level themselves.
struct FirstRunLiftPage: View {
    let next: () -> Void
    @State private var lift = FirstRunLift()
    @Environment(\.firstRunIsShort) private var isShort

    var body: some View {
        FirstRunPage(spacing: isShort ? 12 : 20) {
            FirstRunHeading(FirstRunCopy.liftTitle)
            Button {
                withAnimation(.easeOut(duration: 0.35)) { lift.lift() }
            } label: {
                FirstRunBenchPress(size: isShort ? 164 : 214)
                    .frame(width: isShort ? 180 : 230, height: isShort ? 180 : 230)
                    .firstRunFrame()
            }
            .buttonStyle(FirstRunBarPress())
            .accessibilityIdentifier("phone.firstRun.lift")
            HStack(spacing: 12) {
                ForEach(0..<FirstRunLift.sets, id: \.self) { set in
                    Rectangle()
                        .fill(set < lift.setsDone ? IronroadStyle.progress : IronroadStyle.frame)
                        .overlay { Rectangle().strokeBorder(FirstRunPalette.outline, lineWidth: 2) }
                        .frame(width: 62, height: 14)
                }
            }
            FirstRunLine(lift.hint, colour: FirstRunPalette.line)
            chest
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

    private var chest: some View {
        ZStack {
            SkillIcon(skill: .chest).frame(width: 80, height: 80)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .padding(.leading, 12).padding(.bottom, 22)
            Text(Skill.chest.displayName)
                .font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.figure)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.trailing, 12).padding(.top, 8)
            Text("\(lift.level)")
                .font(IronroadStyle.gameFont(size: 52)).foregroundStyle(IronroadStyle.figure)
                .contentTransition(.numericText())
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.trailing, 14).padding(.bottom, 16)
                .accessibilityIdentifier("phone.firstRun.level")
            FirstRunBar(progress: lift.progress, height: 5)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(8)
        }
        .frame(width: 214, height: 128)
        .background(IronroadStyle.skillStone)
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(lift.isDone ? IronroadStyle.figure : IronroadStyle.skillBevel, lineWidth: 3)
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

/// The bar dips under the thumb.
private struct FirstRunBarPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.offset(y: configuration.isPressed ? 5 : 0)
    }
}

struct FirstRunLootPage: View {
    let next: () -> Void
    @State private var isOut = false
    @Environment(\.firstRunIsShort) private var isShort

    var body: some View {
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
        .onAppear { isOut = true }
    }

    /// Each prize rises out of the casket in turn.
    private func loot(_ picture: String, _ name: String, after delay: Double) -> some View {
        VStack(spacing: 8) {
            Image(picture).resizable().scaledToFit().frame(width: 84, height: 84)
            Text(name).font(IronroadStyle.gameFont(size: 23)).foregroundStyle(IronroadStyle.figure)
                .lineLimit(1)
        }
        .frame(maxWidth: 104)
        .scaleEffect(isOut ? 1 : 0.2)
        .offset(y: isOut ? 0 : 190)
        .animation(.easeOut(duration: 0.6).delay(delay), value: isOut)
    }
}

struct FirstRunRestPage: View {
    let next: () -> Void
    @State private var hasSlept = false
    @Environment(\.firstRunIsShort) private var isShort

    private var energy: Int { hasSlept ? 100 : 18 }
    private var colour: Color { hasSlept ? IronroadStyle.progress : IronroadStyle.decayText }

    var body: some View {
        FirstRunPage(spacing: isShort ? 10 : 22) {
            FirstRunHeading(FirstRunCopy.restTitle)
            Spacer(minLength: 0)
            ZStack {
                Circle().fill(IronroadStyle.inset)
                Circle().stroke(IronroadStyle.diaryBarEmpty, lineWidth: 18)
                Circle().trim(from: 0, to: Double(energy) / 100)
                    .stroke(colour, lineWidth: 18)
                    .rotationEffect(.degrees(-90))
                RecoveryEnergyBootIcon().frame(width: isShort ? 84 : 112, height: isShort ? 84 : 112)
            }
            .frame(width: isShort ? 156 : 208, height: isShort ? 156 : 208)
            .padding(isShort ? 10 : 14)
            Text("\(energy)")
                .font(IronroadStyle.gameFont(size: 54)).foregroundStyle(colour)
                .contentTransition(.numericText())
                .accessibilityIdentifier("phone.firstRun.energy")
            FirstRunLine(hasSlept ? FirstRunCopy.restReady : FirstRunCopy.restWorn, size: 26)
            Button {
                withAnimation(.easeInOut(duration: 1)) { hasSlept.toggle() }
            } label: {
                VStack(spacing: 4) {
                    RecoverySleepMoonIcon().frame(width: 60, height: 60)
                    Text(hasSlept ? FirstRunCopy.restAgain : FirstRunCopy.restSleep)
                        .font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.cream)
                }
                .frame(width: 120, height: 104)
                .firstRunFrame()
            }
            .buttonStyle(FirstRunBarPress())
            .accessibilityIdentifier("phone.firstRun.sleep")
            Spacer(minLength: 0)
            FirstRunPips(current: 2)
            FirstRunPrimaryButton(FirstRunCopy.next, action: next)
        }
    }
}
