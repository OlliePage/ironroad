import IronroadCore
import SwiftUI

// The four screens that show the game, on an iPad.

extension FirstRunGatePage {
    func pad(_ arrangement: FirstRunArrangement) -> some View {
        FirstRunPadPage(step: .gate, hanging: .init(picture: .gate(dim: 0, shade: 0.6))) { _ in
            EmptyView()
        } words: {
            Text(FirstRunCopy.gateTitle)
                .font(IronroadStyle.gameFont(size: arrangement.size(132)))
                .foregroundStyle(IronroadStyle.figure)
                .shadow(color: .black, radius: 0, x: 4, y: 4)
                .lineLimit(1).minimumScaleFactor(0.5)
                .padding(.bottom, arrangement.size(18))
            FirstRunPadLine(FirstRunCopy.gateLine, size: arrangement.size(38, atLeast: 25))
                .padding(.bottom, arrangement.size(36))
            FirstRunPadHeading(FirstRunCopy.gateShutTitle, size: 58)
                .padding(.bottom, arrangement.size(14))
            FirstRunPadLine(FirstRunCopy.gateShutLine, size: arrangement.size(32, atLeast: 25))
        } foot: {
            FirstRunPadFoot { FirstRunPrimaryButton(FirstRunCopy.gateAction, action: next) }
        }
    }
}

extension FirstRunLiftPage {
    func pad(_ arrangement: FirstRunArrangement) -> some View {
        FirstRunPadPage(step: .levelUp, gap: 44) { canvas in
            let parchment = canvas(132, atLeast: 96)
            VStack(spacing: 0) {
                // The parchment's own room, kept from the start so that
                // nothing moves when it drops in.
                Color.clear.frame(height: parchment)
                bar {
                    FirstRunBenchPress(size: FirstRunArrangement.sprite(canvas(672)), drawing: drawing)
                        .contentShape(Rectangle())
                }
                .keyboardShortcut(.space, modifiers: [])
                marks(width: canvas(150), height: canvas(22, atLeast: 14), spacing: canvas(20))
                    .padding(.top, canvas(10))
                FirstRunPadLine(lift.hint, size: canvas(34, atLeast: 25), colour: FirstRunPalette.line)
                    .padding(.top, canvas(22))
            }
            .frame(maxHeight: .infinity)
            .overlay(alignment: .top) {
                if lift.isDone {
                    FirstRunLevelUp(skill: .chest, level: lift.level, icon: canvas(80, atLeast: 46),
                                    title: canvas(38, atLeast: 25), line: canvas(32, atLeast: 22))
                        .frame(width: canvas(576, atLeast: 340))
                        .padding(.top, canvas(30))
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .allowsHitTesting(false)
                        .containerIdentifier("phone.firstRun.levelUp.parchment")
                }
            }
        } words: {
            FirstRunPadHeading(FirstRunCopy.liftTitle)
                .padding(.bottom, arrangement.size(arrangement.kind == .side ? 44 : 26))
            chest(scale: arrangement.size(400, atLeast: 214) / 214, icon: 92,
                  name: arrangement.size(36, atLeast: 22), level: arrangement.size(96, atLeast: 52))
        } foot: {
            FirstRunPadFoot(pips: 0) { FirstRunPrimaryButton(FirstRunCopy.next, action: next) }
        }
    }
}

extension FirstRunLootPage {
    func pad(_ arrangement: FirstRunArrangement) -> some View {
        FirstRunPadPage(step: .loot, hanging: .init(picture: .glow), gap: 44) { canvas in
            VStack(spacing: 0) {
                HStack(alignment: .bottom, spacing: canvas(16)) {
                    prize("RoadwardenLampStandard", FirstRunCopy.lootLamp, zoom: 1.33, after: 0.1, canvas)
                    prize("Item_bonus_xp_potion", FirstRunCopy.lootPotion, after: 0.3, canvas)
                    prize("Item_fragment_iron_frame", FirstRunCopy.lootFragment, after: 0.5, canvas)
                }
                Image(LootCasketArt.open).resizable().scaledToFit()
                    .frame(width: canvas(660), height: canvas(660))
            }
        } words: {
            FirstRunPadHeading(FirstRunCopy.lootTitle)
        } foot: {
            FirstRunPadFoot(pips: 1) { FirstRunPrimaryButton(FirstRunCopy.next, action: next) }
        }
    }

    private func prize(_ picture: String, _ name: String, zoom: CGFloat = 1, after delay: Double,
                       _ canvas: FirstRunCanvas) -> some View {
        loot(picture, name, after: delay, size: canvas(176), zoom: zoom, words: canvas(34, atLeast: 23),
             width: canvas(214), rise: canvas(400))
    }
}

extension FirstRunRestPage {
    func pad(_ arrangement: FirstRunArrangement) -> some View {
        let moon = FirstRunArrangement.sprite(arrangement.size(160))
        return FirstRunPadPage(step: .rest, gap: 44) { canvas in
            let band = canvas(50)
            VStack(spacing: 0) {
                ring(size: canvas(530), band: band, boot: FirstRunArrangement.sprite(canvas(330), step: 64))
                    .padding(band / 2)
                    // The empty part of the ring is nearly the colour of the wall behind it.
                    .overlay { Circle().strokeBorder(FirstRunPalette.outline, lineWidth: 2) }
                figure(size: canvas(124, atLeast: 54))
                    .padding(.top, canvas(34))
                FirstRunPadLine(feeling, size: canvas(40, atLeast: 26))
                    .padding(.top, canvas(10))
            }
        } words: {
            FirstRunPadHeading(FirstRunCopy.restTitle)
                .padding(.bottom, arrangement.size(arrangement.kind == .side ? 44 : 26))
            sleep(width: arrangement.size(228, atLeast: 120), height: arrangement.size(200, atLeast: 104),
                  moon: moon, trim: moon * 0.11, words: arrangement.size(33, atLeast: 20))
                .keyboardShortcut(.space, modifiers: [])
        } foot: {
            FirstRunPadFoot(pips: 2) { FirstRunPrimaryButton(FirstRunCopy.next, action: next) }
        }
    }
}
