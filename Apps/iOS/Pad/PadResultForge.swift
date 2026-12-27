import IronroadCore
import SwiftUI

/// The forge on iPad. The scene, its clock and its strikes are the iPhone's;
/// the words stand clear of the metal instead of over it.
extension PhoneKineticsForgeView {
    private static let ground = Color(red: 0.055, green: 0.047, blue: 0.031)

    func padComposition(time: Double, window: CGSize) -> some View {
        let motion = ForgeMotion(time: time, makesCoins: receipt.forged > 0)
        let panel = CGSize(width: window.width - 16, height: window.height - 10)
        let layout = ForgeSceneLayout.make(panel: panel, skillCount: awards.count)
        return ZStack(alignment: .topLeading) {
            padScene(motion, layout: layout, isBeside: panel.width > panel.height)
            padWords(motion, layout: layout)
                .frame(width: layout.wordsWidth)
                .frame(width: layout.words.width, height: layout.words.height)
                .offset(x: layout.words.minX, y: layout.words.minY)
            padBar(layout: layout, width: panel.width)
        }
        .frame(width: panel.width, height: panel.height, alignment: .topLeading)
        .background(Self.ground)
        .clipShape(RoundedRectangle(cornerRadius: PhoneShellOverlayLayout.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: PhoneShellOverlayLayout.cornerRadius)
                .strokeBorder(PadPanes.outline, lineWidth: PadPanes.outlineWidth)
                .allowsHitTesting(false)
        }
        .frame(width: window.width, height: window.height)
        .padMainKeys(displayedStage != .forging) { advance() }
        .padCloseKey(action: close)
    }

    private func padBar(layout: ForgeSceneLayout, width: CGFloat) -> some View {
        ZStack {
            Text(Self.title)
                .font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.muted)
                .position(x: layout.words.minX + layout.words.width / 2, y: ForgeSceneLayout.barHeight / 2)
            HStack {
                Button("Close", action: close)
                    .buttonStyle(PadMomentButtonStyle(look: .quiet, width: 104))
                    .accessibilityIdentifier("pad.outcome.close")
                Spacer(minLength: 0)
                Button("Skip", action: skip)
                    .buttonStyle(PadMomentButtonStyle(look: .quiet, width: 104))
                    .accessibilityIdentifier("phone.forge.skip")
            }
            .padding(.horizontal, 22)
        }
        .frame(width: width, height: ForgeSceneLayout.barHeight)
    }

    private func padScene(_ motion: ForgeMotion, layout: ForgeSceneLayout, isBeside: Bool) -> some View {
        let clear = Self.ground.opacity(0)
        // Upright, the picture is narrower than the panel and fades at its own sides.
        let side = layout.picture.minX / layout.scene.width, fade = layout.picture.width / layout.scene.width * 0.16
        return ZStack {
            Image("KineticsForgeDie").resizable().interpolation(.none)
                .frame(width: layout.picture.width, height: layout.picture.height)
                .position(x: layout.picture.midX, y: layout.picture.midY)
            LinearGradient(stops: isBeside
                ? [.init(color: Self.ground.opacity(0.85), location: 0), .init(color: clear, location: 0.16),
                   .init(color: clear, location: 0.84), .init(color: Self.ground, location: 1)]
                : [.init(color: Self.ground, location: 0), .init(color: clear, location: 0.24),
                   .init(color: clear, location: 0.68), .init(color: Self.ground, location: 0.98)],
                startPoint: .top, endPoint: .bottom)
            LinearGradient(stops: isBeside
                ? [.init(color: clear, location: 0.78), .init(color: Self.ground, location: 1)]
                : [.init(color: Self.ground, location: side), .init(color: clear, location: side + fade),
                   .init(color: clear, location: 1 - side - fade), .init(color: Self.ground, location: 1 - side)],
                startPoint: .leading, endPoint: .trailing)
            work(motion, contact: layout.contact, scale: layout.scale,
                 sourceY: max(40, layout.contact.y - 262 * layout.scale), energyScale: layout.scale)
        }
        .frame(width: layout.scene.width, height: layout.scene.height)
        .offset(y: motion.impact * 3)
        .clipped()
        .allowsHitTesting(false)
    }

    // MARK: The words

    private func padWords(_ motion: ForgeMotion, layout: ForgeSceneLayout) -> some View {
        let reveal = shown(motion)
        return VStack(spacing: 0) {
            VStack(spacing: 12) {
                Text(headline).font(IronroadStyle.gameFont(size: 36)).foregroundStyle(IronroadStyle.cream)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text(subheadline).font(IronroadStyle.gameFont(size: 19)).foregroundStyle(IronroadStyle.muted)
            }
            .frame(height: ForgeSceneLayout.headlineHeight, alignment: .top)
            ZStack(alignment: .top) {
                padEffort(motion, grid: layout.skills, room: layout.sharedHeight - ForgeSceneLayout.effortHeight)
                    .opacity(1 - motion.effortFade)
                    .offset(y: motion.effortFade * 30)
                padForged
                    .opacity(reveal)
                    .offset(y: (1 - reveal) * 10)
            }
            .frame(height: layout.sharedHeight, alignment: .top)
            .padding(.vertical, ForgeSceneLayout.gap)
            Button(displayedStage.actionTitle, action: advance)
                .buttonStyle(PadMomentButtonStyle(width: .infinity, height: ForgeSceneLayout.buttonHeight, size: 24))
                .disabled(displayedStage == .forging)
                .accessibilityIdentifier("phone.forge.advance")
        }
        .multilineTextAlignment(.center)
    }

    private func padEffort(_ motion: ForgeMotion, grid: ForgeSkillGrid, room: CGFloat) -> some View {
        let fits = grid.height <= room
        return VStack(spacing: 0) {
            VStack(spacing: 10) {
                IronroadStyle.numberText(XPFormat.whole(totalXP * motion.countUp), size: 64)
                    .foregroundStyle(IronroadStyle.figure)
                Text("workout XP earned").font(IronroadStyle.gameFont(size: 20)).foregroundStyle(IronroadStyle.cream)
            }
            .frame(height: ForgeSceneLayout.effortHeight, alignment: .top)
            ScrollView {
                // Fewer than a row stand in the middle, as wide apart as a full one.
                PadCentredRows(items: awards, columns: grid.columns, spacing: ForgeSkillGrid.rowGap) { index, award in
                    VStack(spacing: 6) {
                        if grid.icon > 0 {
                            SkillIcon(skill: award.skill).frame(width: grid.icon, height: grid.icon).padding(.bottom, 4)
                        }
                        Text(award.skill.displayName).font(IronroadStyle.gameFont(size: 17))
                            .foregroundStyle(IronroadStyle.muted).lineLimit(1).minimumScaleFactor(0.7)
                        IronroadStyle.numberText("+\(XPFormat.whole(award.xpAwarded * motion.skillCountUp(index)))", size: 22)
                            .foregroundStyle(IronroadStyle.figure).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .padding(.horizontal, 3)
                }
                .frame(height: grid.height)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled(fits)
            .allowsHitTesting(!fits)
        }
    }

    private var padForged: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0).frame(maxHeight: 30)
            if receipt.forged > 0 {
                IronroadStyle.numberText("+\(CountFormat.whole(receipt.forged))", size: 88)
                    .foregroundStyle(IronroadStyle.figure).lineLimit(1).minimumScaleFactor(0.6)
                Text(Self.forgedCaption).font(IronroadStyle.gameFont(size: 28)).foregroundStyle(IronroadStyle.cream)
                    .padding(.top, 10)
            } else {
                Text(Self.nothingForged.title).font(IronroadStyle.gameFont(size: 32)).foregroundStyle(IronroadStyle.figure)
                Text(Self.nothingForged.line).font(IronroadStyle.gameFont(size: 19)).foregroundStyle(IronroadStyle.muted)
                    .padding(.top, 12)
            }
            Spacer(minLength: 20)
            walletSummary
        }
    }
}

/// Rows whose last one, when it is short, stands in the middle.
private struct PadCentredRows<Item, Cell: View>: View {
    let items: [Item]
    let columns: Int
    let spacing: CGFloat
    @ViewBuilder let cell: (Int, Item) -> Cell

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: spacing) {
                ForEach(Array(stride(from: 0, to: items.count, by: columns)), id: \.self) { start in
                    HStack(spacing: 0) {
                        ForEach(start..<min(start + columns, items.count), id: \.self) { index in
                            cell(index, items[index]).frame(width: proxy.size.width / CGFloat(columns))
                        }
                    }
                }
            }
            .frame(width: proxy.size.width)
        }
    }
}
