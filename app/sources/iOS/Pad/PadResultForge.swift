import IronroadCore
import SwiftUI

/// The forge on iPad. The scene and everything that happens in it are the
/// iPhone's; the words stand clear of the metal instead of over it.
extension PhoneKineticsForgeView {
    private static let ground = Color(red: 0.055, green: 0.047, blue: 0.031)

    func padComposition(window: CGSize) -> some View {
        let panel = CGSize(width: window.width - 16, height: window.height - 10)
        let layout = ForgeSceneLayout.make(panel: panel, skillCount: awards.count)
        forge.places = layout.places
        return ZStack(alignment: .topLeading) {
            padScene(layout: layout, isBeside: panel.width > panel.height)
            padWords(layout: layout)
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
        .simultaneousGesture(hold)
        .frame(width: window.width, height: window.height)
        .padMainKeys(forge.phase != .forging) { advance() }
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

    private func padScene(layout: ForgeSceneLayout, isBeside: Bool) -> some View {
        let clear = Self.ground.opacity(0), scale = layout.scale, contact = layout.contact
        // Upright, the picture is narrower than the panel and fades at its own sides.
        let side = max(0, layout.picture.minX / layout.scene.width), fade = layout.picture.width / layout.scene.width * 0.16
        return ZStack {
            scene(moment: forge.realTime, contact: contact, scale: scale, ground: Self.ground, fadesIntoPage: false)
            Group {
                LinearGradient(stops: isBeside
                    ? [.init(color: Self.ground.opacity(0.85), location: 0), .init(color: clear, location: 0.16),
                       .init(color: clear, location: 0.84), .init(color: Self.ground, location: 1)]
                    : [.init(color: Self.ground, location: 0), .init(color: clear, location: 0.24),
                       .init(color: clear, location: 0.82), .init(color: Self.ground, location: 1)],
                    startPoint: .top, endPoint: .bottom)
                LinearGradient(stops: isBeside
                    ? [.init(color: clear, location: 0.78), .init(color: Self.ground, location: 1)]
                    : [.init(color: Self.ground, location: side), .init(color: clear, location: side + fade),
                       .init(color: clear, location: 1 - side - fade), .init(color: Self.ground, location: 1 - side)],
                    startPoint: .leading, endPoint: .trailing)
            }
            .allowsHitTesting(false)
            skillWords(layout.place(_:), scale: scale)
            pouchWords(at: layout.place(forge.places.pouch), scale: scale)
        }
        .frame(width: layout.scene.width, height: layout.scene.height)
        .clipped()
    }

    // MARK: The words

    private var headline: String {
        switch forge.phase {
        case .counting, .ready: "Your effort, ready to forge"
        case .forging: "Effort, made metal"
        case .done: receipt.forged > 0 ? "Made to carry you" : "Every spark counts"
        }
    }

    private func padWords(layout: ForgeSceneLayout) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                // Not shrunk to fit: the drawn comma would keep its full size.
                ViewThatFits(in: .horizontal) {
                    IronroadStyle.wordsText(headline, size: 36).lineLimit(1)
                    IronroadStyle.wordsText(headline, size: 29).lineLimit(1)
                }
                .foregroundStyle(IronroadStyle.cream)
                Text(forge.phase == .forging ? "At the forge" : "Workout complete")
                    .font(IronroadStyle.gameFont(size: 19)).foregroundStyle(IronroadStyle.muted)
            }
            .frame(height: ForgeSceneLayout.headlineHeight, alignment: .top)
            ZStack {
                padEffort(grid: layout.skills, room: layout.sharedHeight - ForgeSceneLayout.effortHeight)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .opacity(1 - forge.resultAlpha)
                result.opacity(forge.resultAlpha)
            }
            .frame(height: layout.sharedHeight, alignment: .top)
            .padding(.vertical, ForgeSceneLayout.gap)
            ZStack {
                holdPrompt
                Button(actionTitle, action: advance)
                    .buttonStyle(PadMomentButtonStyle(width: .infinity, height: ForgeSceneLayout.buttonHeight, size: 24))
                    .modifier(ForgeActionFade(isShown: forge.phase != .forging))
                    .accessibilityIdentifier("phone.forge.advance")
            }
        }
        .multilineTextAlignment(.center)
    }

    /// The skills stay while the hammer works, and each is marked as it strikes.
    private func padEffort(grid: ForgeSkillGrid, room: CGFloat) -> some View {
        let fits = grid.height <= room
        let struck = Set(forge.blows.prefix(forge.strikes).compactMap(\.award))
        let now = forge.current.flatMap { forge.blows[$0.blow].award }
        return VStack(spacing: 0) {
            VStack(spacing: 10) {
                IronroadStyle.numberText(XPFormat.whole(totalXP * forge.counted), size: 64)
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
                        IronroadStyle.numberText("+\(XPFormat.whole(award.xpAwarded * countUp(index)))", size: 22)
                            .foregroundStyle(IronroadStyle.figure).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .padding(.horizontal, 3)
                    .opacity(1 - forge.rowAlpha * (struck.contains(index) || now == index ? 0 : 0.6))
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(IronroadStyle.progress).frame(width: 28, height: 3).offset(y: 7)
                            .opacity(struck.contains(index) ? 1 : 0)
                    }
                }
                .frame(height: grid.height)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled(fits)
            .allowsHitTesting(!fits)
        }
    }
}

private extension ForgeSceneLayout {
    func place(_ point: CGPoint) -> CGPoint { CGPoint(x: contact.x + point.x * scale, y: contact.y + point.y * scale) }

    /// The skill hangs clear of Close.
    var places: ForgePlaces {
        let top = (Self.barHeight + 62 * scale - contact.y) / scale
        return ForgePlaces(skillSpot: CGPoint(x: -95, y: max(-358, top)), lastSkillSpot: CGPoint(x: -79, y: max(-354, top)))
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
