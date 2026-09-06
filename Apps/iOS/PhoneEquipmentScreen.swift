import IronroadCore
import SwiftUI

/// Server-backed worn equipment. Empty sockets remain honest; the weapon slot
/// becomes live only after the unique drop is terminal and explicitly equipped.
struct PhoneEquipmentScreen: View {
    @ObservedObject var viewModel: PhoneEquipmentViewModel

    var body: some View {
        HStack(spacing: 0) {
            PhoneEquipmentCabinetPillar()
                .frame(width: 22)

            equipmentCanvas

            PhoneEquipmentCabinetPillar(isTrailing: true)
                .frame(width: 22)
        }
        .background(EquipmentSurfacePalette.keyline)
        .preferredColorScheme(.dark)
    }

    private var equipmentCanvas: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let gridHeight = min(358, width * 1.105)
            let slotSide = min(66, max(60, width * 0.198))

            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ZStack {
                        EquipmentRailLayer(segments: PhoneWornSlot.railSegments)

                        ForEach(PhoneWornSlot.allCases) { slot in
                            PhoneWornSlotCard(
                                slot: slot,
                                item: slot == .weapon
                                    ? viewModel.equippedWeapon
                                    : nil
                            )
                                .frame(width: slotSide, height: slotSide)
                                .position(
                                    x: width * slot.position.x,
                                    y: gridHeight * slot.position.y
                                )
                        }
                    }
                    .frame(height: gridHeight)
                    .accessibilityElement(children: .contain)

                    PhoneEquipmentBonusSummary(
                        equippedWeapon: viewModel.equippedWeapon
                    )
                        .padding(.horizontal, 18)
                        .padding(.top, 18)

                    if let weapon = viewModel.weapon {
                        PhoneEquipmentItemPanel(
                            item: weapon,
                            isUpdating: viewModel.isUpdating,
                            toggle: {
                                Task {
                                    await viewModel.setWeaponEquipped(
                                        !weapon.isEquipped
                                    )
                                }
                            }
                        )
                        .padding(.horizontal, 18)
                        .padding(.top, 14)
                    }

                    if let errorMessage = viewModel.errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(IronroadStyle.decayText)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 18)
                            .padding(.top, 10)
                    }

                    Spacer(minLength: 16)
                }
                .padding(.top, 7)
                .frame(
                    minWidth: proxy.size.width,
                    maxWidth: proxy.size.width,
                    minHeight: proxy.size.height,
                    alignment: .top
                )
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.top)
            .refreshable { await viewModel.refresh() }
        }
        .equipmentBoardSurface(seed: 5_010)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(equipmentAccessibilityLabel)
        .accessibilityIdentifier("phone.equipment.screen")
    }

    private var equipmentAccessibilityLabel: String {
        guard let item = viewModel.equippedWeapon else {
            return "Worn equipment. Zero of eleven slots equipped."
        }
        return "Worn equipment. One of eleven slots equipped. \(item.item.name), weapon."
    }
}

/// The first server-backed inventory item and the remaining empty bag slots.
struct PhoneInventoryScreen: View {
    @ObservedObject var viewModel: PhoneEquipmentViewModel
    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 6),
        count: 4
    )
    private let slotCount = 28

    var body: some View {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    inventoryHeading

                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(0..<slotCount, id: \.self) { index in
                            if index == 0, let weapon = viewModel.weapon {
                                PhoneInventoryItemSlot(item: weapon)
                            } else {
                                PhoneEmptyInventorySlot(index: index)
                            }
                        }
                    }
                    .padding(9)
                    .stoneSurface(
                        IronroadStyle.phoneFrame,
                        border: IronroadStyle.phoneBevelDark,
                        cornerRadius: 6,
                        seed: 5_100,
                        shadow: true
                    )

                    inventoryMessage
                }
                .frame(maxWidth: 420)
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 30)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .refreshable { await viewModel.refresh() }
        }
        .navigationTitle("Inventory")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(IronroadStyle.phoneRail, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("phone.inventory.screen")
    }

    private var inventoryHeading: some View {
        HStack(spacing: 12) {
            PixelIcon(rows: InterfacePixelArt.pack)
                .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 1) {
                Text("BACKPACK")
                    .font(IronroadStyle.gameFont(size: 23))
                    .foregroundStyle(IronroadStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                Text("\(viewModel.state.items.count) OF \(slotCount) SLOTS USED")
                    .font(.system(size: 9, weight: .heavy))
                    .tracking(0.8)
                    .foregroundStyle(IronroadStyle.header)
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .stoneSurface(
            IronroadStyle.phoneRail,
            border: IronroadStyle.phoneBronze,
            cornerRadius: 4,
            seed: 5_110,
            shadow: true
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("phone.inventory.summary")
    }

    private var inventoryMessage: some View {
        Group {
            if let weapon = viewModel.weapon {
                PhoneEquipmentItemPanel(
                    item: weapon,
                    isUpdating: viewModel.isUpdating,
                    toggle: {
                        Task {
                            await viewModel.setWeaponEquipped(!weapon.isEquipped)
                        }
                    }
                )
            } else {
                VStack(spacing: 5) {
                    Text("YOUR BACKPACK IS EMPTY")
                        .font(IronroadStyle.gameFont(size: 17))
                        .foregroundStyle(IronroadStyle.cream)
                    Text(
                        viewModel.isLoading
                            ? "Checking the server-backed drop ledger…"
                            : "The Ironbound Barbell can drop from scored workouts. Higher base XP improves the roll, up to 25%."
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(IronroadStyle.muted)
                    .multilineTextAlignment(.center)

                    if let errorMessage = viewModel.errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(IronroadStyle.decayText)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity)
                .stoneSurface(
                    IronroadStyle.well,
                    border: IronroadStyle.skillBevelShade,
                    cornerRadius: 4,
                    seed: 5_120
                )
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Compact profile module intended for the space immediately below Skills.
/// It is fully live for levels and the server-authoritative weapon loadout.
struct PhoneAdventurerSummaryCard: View {
    let totalLevel: Int?
    let fitnessLevel: Int?
    let skillCount: Int
    let equippedWeapon: OwnedEquipmentItemPayload?
    let openWornEquipment: () -> Void
    /// The equipment-profile bake, forwarded from `PhoneRootScreen` through
    /// `PhoneSkillGridScreen`. `nil` until plan A's bake pipeline produces
    /// one matching the live appearance (or the baked-avatar toggle is
    /// off), in which case this shows the pixel-art fallback instead.
    let bake: LoadedBake?

    init(
        totalLevel: Int?,
        fitnessLevel: Int?,
        skillCount: Int,
        equippedWeapon: OwnedEquipmentItemPayload?,
        bake: LoadedBake? = nil,
        openWornEquipment: @escaping () -> Void
    ) {
        self.totalLevel = totalLevel
        self.fitnessLevel = fitnessLevel
        self.skillCount = skillCount
        self.equippedWeapon = equippedWeapon
        self.bake = bake
        self.openWornEquipment = openWornEquipment
    }

    var body: some View {
        HStack(spacing: 11) {
            PhoneCompactAvatarStage(equippedWeapon: equippedWeapon, bake: bake)
                .frame(width: 99, height: 128)

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("ADVENTURER")
                            .font(IronroadStyle.gameFont(size: 18))
                            .foregroundStyle(IronroadStyle.cream)
                        Text("\(skillCount) SKILLS")
                            .font(.system(size: 8, weight: .heavy))
                            .tracking(0.8)
                            .foregroundStyle(IronroadStyle.header)
                    }

                    Spacer(minLength: 6)

                    VStack(alignment: .trailing, spacing: -1) {
                        Text("TOTAL LEVEL")
                            .font(.system(size: 8, weight: .heavy))
                            .tracking(0.65)
                            .foregroundStyle(IronroadStyle.header)
                        Text(display(totalLevel))
                            .font(IronroadStyle.gameFont(size: 28))
                            .foregroundStyle(IronroadStyle.figure)
                            .contentTransition(.numericText())
                            .shadow(color: .black, radius: 0, x: 1, y: 1)
                    }
                }

                HStack(spacing: 5) {
                    Text("FITNESS")
                        .font(.system(size: 8, weight: .heavy))
                        .tracking(0.7)
                        .foregroundStyle(IronroadStyle.header)
                    Text(display(fitnessLevel))
                        .font(IronroadStyle.gameFont(size: 16))
                        .foregroundStyle(IronroadStyle.figure)
                }

                Spacer(minLength: 0)

                Button(action: openWornEquipment) {
                    HStack(spacing: 7) {
                        PixelIcon(rows: InterfacePixelArt.wornEquipment)
                            .frame(width: 22, height: 22)

                        VStack(alignment: .leading, spacing: 0) {
                            Text("WORN EQUIPMENT")
                                .font(IronroadStyle.gameFont(size: 13))
                                .foregroundStyle(IronroadStyle.cream)
                            Text(
                                equippedWeapon?.item.name.uppercased()
                                    ?? "NO DROPS EQUIPPED"
                            )
                                .font(.system(size: 7, weight: .heavy))
                                .tracking(0.45)
                                .foregroundStyle(IronroadStyle.subdued)
                        }

                        Spacer(minLength: 2)

                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .black))
                            .foregroundStyle(IronroadStyle.header)
                    }
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(IronroadStyle.inset)
                    .overlay {
                        RoundedRectangle(cornerRadius: 2)
                            .stroke(IronroadStyle.phoneBevelDark, lineWidth: 1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open worn equipment")
                .accessibilityValue(
                    equippedWeapon.map { "\($0.item.name) equipped" }
                        ?? "No drops equipped"
                )
                .accessibilityHint("Opens all worn equipment slots and active bonuses")
                .accessibilityIdentifier("phone.skills.open-worn-equipment")
            }
            .padding(.vertical, 10)
            .padding(.trailing, 10)
        }
        .frame(maxWidth: .infinity, minHeight: 148, maxHeight: 156)
        .padding(.leading, 8)
        .stoneSurface(
            IronroadStyle.phoneFrame,
            border: IronroadStyle.phoneBronze,
            cornerRadius: 6,
            seed: 5_200,
            shadow: true
        )
        .accessibilityElement(children: .contain)
    }

    private func display(_ value: Int?) -> String {
        value.map(String.init) ?? "—"
    }
}

/// A layer aligned to the adventurer's 20 x 24 pixel canvas.
/// Equipment and pets can be added as independent transparent matrices once
/// they exist in the persisted reward model; the base never has to be redrawn.
struct PhoneAdventurerAvatarLayer: Identifiable, Hashable {
    let id: String
    let rows: [String]

    init(id: String, rows: [String]) {
        self.id = id
        self.rows = rows
    }
}

/// Code-native neutral player art with explicit render layers:
/// base -> zero or more future equipment overlays -> optional future pet.
///
/// With `bake` set, draws the equipment profile's `idle_stand` sprite at the
/// current yaw instead (a horizontal drag rotates through the atlas's yaws);
/// the pixel-art layers above stay the fallback when there is no bake, which
/// is every build until plan A's bake pipeline produces one (design "The
/// app": PhoneAdventurerAvatar).
struct PhoneAdventurerAvatar: View {
    let equipmentLayers: [PhoneAdventurerAvatarLayer]
    let petLayer: PhoneAdventurerAvatarLayer?
    let bake: LoadedBake?
    /// See `WorldMapAvatarMarker.onClipComplete`. `idle_stand` (the only
    /// clip drawn here) is a `loop`, which never completes, but this is
    /// wired the same way for consistency and in case a future equipment
    /// pose is a `once` clip.
    let onClipComplete: () -> Void

    @State private var yawIndex = 0
    @State private var yawIndexAtDragStart = 0
    @State private var animator = AvatarAnimator()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Metrics {
        static let pointsPerYawStep: CGFloat = 24
        static let tickInterval: TimeInterval = 1.0 / 30.0
    }

    init(
        equipmentLayers: [PhoneAdventurerAvatarLayer] = [],
        petLayer: PhoneAdventurerAvatarLayer? = nil,
        bake: LoadedBake? = nil,
        onClipComplete: @escaping () -> Void = {}
    ) {
        self.equipmentLayers = equipmentLayers
        self.petLayer = petLayer
        self.bake = bake
        self.onClipComplete = onClipComplete
    }

    var body: some View {
        Group {
            if let bake {
                bakedBody(bake: bake)
            } else {
                pixelArtBody
            }
        }
        .aspectRatio(20.0 / 24.0, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private var pixelArtBody: some View {
        ZStack {
            PixelIcon(rows: InterfacePixelArt.adventurer)

            ForEach(equipmentLayers) { layer in
                PixelIcon(rows: layer.rows)
            }

            if let petLayer {
                PixelIcon(rows: petLayer.rows)
            }
        }
    }

    private func bakedBody(bake: LoadedBake) -> some View {
        let yaws = bake.atlas.yawsDeg.sorted()
        let yaw = yaws.isEmpty ? 0 : yaws[((yawIndex % yaws.count) + yaws.count) % yaws.count]
        // The stage is a fixed frame in points and the equipment profile is
        // 160 px/m, so the sprite is scaled to fit a standing character into
        // the stage and anchored by its ground point near the stage's bottom
        // edge; `.position` centres the ground point there and
        // `AvatarSpriteView` offsets the crop around it.
        return TimelineView(.periodic(from: .now, by: Metrics.tickInterval)) { timeline in
            GeometryReader { stage in
                let scale = AvatarSpriteGeometry.stageScale(
                    stageHeight: stage.size.height,
                    pixelsPerMetre: bake.atlas.canvas.pixelsPerMetre
                )
                Group {
                    if let sprite = bakedSprite(bake: bake, yaw: yaw) {
                        AvatarSpriteView(
                            sheet: sprite.image,
                            rect: sprite.rect,
                            groundX: sprite.ground.x,
                            groundY: sprite.ground.y,
                            scale: scale
                        )
                        .position(x: stage.size.width / 2, y: stage.size.height * 0.96)
                    } else {
                        pixelArtBody
                    }
                }
            }
            .onChange(of: timeline.date) { _, date in animator.tick(now: date) }
        }
        .onAppear { configureAnimator(bake: bake) }
        .onChange(of: reduceMotion) { _, _ in configureAnimator(bake: bake) }
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { value in
                    // Accumulates from wherever the avatar already faced,
                    // not from yaw 0 every time a new drag starts.
                    yawIndex = yawIndexAtDragStart + Int(value.translation.width / Metrics.pointsPerYawStep)
                }
                .onEnded { _ in yawIndexAtDragStart = yawIndex }
        )
        .accessibilityAddTraits(.allowsDirectInteraction)
    }

    private func configureAnimator(bake: LoadedBake) {
        guard let clip = bake.atlas.clip(named: "idle_stand") else { return }
        animator.play(clip: clip, reduceMotion: reduceMotion, onComplete: onClipComplete)
    }

    private func bakedSprite(
        bake: LoadedBake,
        yaw: Int
    ) -> (image: CGImage, rect: BakeAtlas.SpriteRect, ground: (x: Double, y: Double))? {
        guard let ground = bake.atlas.ground(yaw: yaw) else { return nil }
        let frames = bake.atlas.frames(clip: "idle_stand", yaw: yaw)
        guard !frames.isEmpty else { return nil }
        let index = min(animator.frameIndex, frames.count - 1)
        guard let rect = frames[index].character,
              let image = try? bake.pageImage(rect.page)
        else { return nil }
        return (image, rect, ground)
    }

    private var accessibilityLabel: String {
        if equipmentLayers.isEmpty, petLayer == nil {
            return "Adventurer, no equipment or pet"
        }
        return "Adventurer"
    }
}

private struct PhoneCompactAvatarStage: View {
    let equippedWeapon: OwnedEquipmentItemPayload?
    /// See `PhoneAdventurerSummaryCard.bake`: forwarded straight through to
    /// `PhoneAdventurerAvatar`.
    var bake: LoadedBake? = nil

    var body: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 4)
                .fill(IronroadStyle.inset)

            Ellipse()
                .fill(.black.opacity(0.55))
                .frame(width: 68, height: 11)
                .blur(radius: 1.5)
                .padding(.bottom, 7)

            PhoneAdventurerAvatar(bake: bake)
                .frame(width: 72, height: 106)
                .padding(.bottom, 10)

            // A baked sprite already composes worn items (design "The bake,
            // frame by frame" step 2), so this separate weapon overlay is
            // only correct for the pixel-art fallback.
            if let equippedWeapon, bake == nil {
                Image(equippedWeapon.item.assetName)
                    .resizable()
                    .renderingMode(.original)
                    .scaledToFit()
                    .rotationEffect(.degrees(-18))
                    .frame(width: 90, height: 90)
                    .offset(x: 10, y: -20)
                    .accessibilityHidden(true)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 4)
                .stroke(IronroadStyle.phoneBevelDark, lineWidth: 2)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 4)
                .inset(by: 2)
                .stroke(IronroadStyle.phoneBronze.opacity(0.4), lineWidth: 1)
        }
        .overlay(alignment: .bottomTrailing) {
            VStack(spacing: -1) {
                PixelIcon(rows: InterfacePixelArt.pet)
                    .saturation(0)
                    .opacity(0.18)
                    .frame(width: 20, height: 20)
                Text("PET")
                    .font(IronroadStyle.gameFont(size: 7))
                    .foregroundStyle(IronroadStyle.subdued.opacity(0.55))
            }
            .padding(5)
            .accessibilityHidden(true)
        }
    }
}

private struct PhoneWornSlotCard: View {
    let slot: PhoneWornSlot
    let item: OwnedEquipmentItemPayload?

    var body: some View {
        Group {
            if let item {
                Image(item.item.assetName)
                    .resizable()
                    .renderingMode(.original)
                    .scaledToFit()
                    .padding(4)
            } else {
                Image(slot.assetName)
                    .resizable()
                    .interpolation(.none)
                    .antialiased(false)
                    .scaledToFit()
                    .saturation(0)
                    .contrast(1.04)
                    .brightness(-0.05)
                    .opacity(0.56)
                    .padding(10)
                    .shadow(
                        color: EquipmentSurfacePalette.slotGlyphShadow,
                        radius: 0,
                        x: -1,
                        y: -1
                    )
                    .shadow(
                        color: EquipmentSurfacePalette.slotGlyphHighlight.opacity(0.42),
                        radius: 0,
                        x: 1,
                        y: 1
                    )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .equipmentSlotSurface(seed: slot.seed)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            item.map { "\(slot.fullName) slot, \($0.item.name) equipped" }
                ?? "\(slot.fullName) slot, empty"
        )
        .accessibilityIdentifier("phone.equipment.slot.\(slot.rawValue)")
    }
}

private struct PhoneEquipmentBonusSummary: View {
    let equippedWeapon: OwnedEquipmentItemPayload?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    bonusHeading
                        .fixedSize(horizontal: true, vertical: false)

                    Spacer(minLength: 2)

                    availabilityLabel
                        .fixedSize(horizontal: true, vertical: false)
                }

                VStack(alignment: .leading, spacing: 2) {
                    bonusHeading
                    availabilityLabel
                }
            }

            PhoneEquipmentCarvedRule()

            Text("SKILL XP BOOSTS")
                .font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(EquipmentSurfacePalette.bonusHeading)
                .shadow(color: .black.opacity(0.6), radius: 0, x: 1, y: 1)
                .lineLimit(1)

            PhoneEquipmentSkillBonusGrid(
                hasIronboundBarbell: equippedWeapon?.item.id == .ironboundBarbell
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(bonusAccessibilityLabel)
    }

    private var bonusHeading: some View {
        Text("EQUIPMENT BONUSES")
            .font(IronroadStyle.gameFont(size: 21))
            .foregroundStyle(EquipmentSurfacePalette.bonusHeading)
            .shadow(color: .black.opacity(0.72), radius: 0, x: 1, y: 1)
            .lineLimit(2)
    }

    private var availabilityLabel: some View {
        Text(equippedWeapon == nil ? "NONE ACTIVE" : "1 ACTIVE")
            .font(IronroadStyle.gameFont(size: 10))
            .tracking(0.8)
            .foregroundStyle(EquipmentSurfacePalette.inscription)
            .lineLimit(1)
    }

    private var bonusAccessibilityLabel: String {
        equippedWeapon == nil
            ? "Equipment bonuses. No modifiers are active."
            : "Equipment bonuses. Ironbound Barbell adds five percent Chest XP to barbell exercises."
    }
}

private struct PhoneEquipmentSkillBonusGrid: View {
    let hasIronboundBarbell: Bool
    private let leftColumn: [Skill] = [
        .chest,
        .shoulders,
        .triceps,
        .quads,
        .glutes,
        .core,
        .conditioning,
        .prayer
    ]
    private let rightColumn: [Skill] = [
        .back,
        .biceps,
        .forearms,
        .hamstrings,
        .calves,
        .endurance,
        .flexibility
    ]

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            skillColumn(leftColumn)

            Rectangle()
                .fill(EquipmentSurfacePalette.keyline.opacity(0.76))
                .frame(width: 1, height: 160)
                .overlay(alignment: .trailing) {
                    Rectangle()
                        .fill(EquipmentSurfacePalette.bevelLight.opacity(0.13))
                        .frame(width: 1)
                        .offset(x: 1)
                }
                .accessibilityHidden(true)

            VStack(spacing: 0) {
                skillColumn(rightColumn)

                Color.clear
                    .frame(height: 20)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func skillColumn(_ skills: [Skill]) -> some View {
        VStack(spacing: 0) {
            ForEach(skills, id: \.self) { skill in
                PhoneEquipmentSkillBonusRow(
                    skill: skill,
                    percentage: hasIronboundBarbell && skill == .chest ? 5 : nil
                )
                    .frame(height: 20)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct PhoneEquipmentSkillBonusRow: View {
    let skill: Skill
    let percentage: Int?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("\(skill.displayName.uppercased()):")
                .font(IronroadStyle.gameFont(size: 12))
                .tracking(0.18)
                .foregroundStyle(EquipmentSurfacePalette.inscription)
                .lineLimit(1)
                .minimumScaleFactor(0.82)

            Spacer(minLength: 3)

            Text(percentage.map { "+\($0)%" } ?? "—")
                .font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(EquipmentSurfacePalette.bonusValue)
                .shadow(color: .black.opacity(0.6), radius: 0, x: 1, y: 1)
                .frame(minWidth: 21, alignment: .trailing)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            percentage.map {
                "\(skill.displayName) XP boost, plus \($0) percent on barbell exercises"
            } ?? "\(skill.displayName) XP boost unavailable"
        )
    }
}

private struct PhoneEquipmentCarvedRule: View {
    var body: some View {
        Rectangle()
            .fill(EquipmentSurfacePalette.keyline.opacity(0.86))
            .frame(height: 1)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(EquipmentSurfacePalette.bevelLight.opacity(0.16))
                    .frame(height: 1)
                    .offset(y: 1)
            }
            .accessibilityHidden(true)
    }
}

private struct PhoneEquipmentItemPanel: View {
    let item: OwnedEquipmentItemPayload
    let isUpdating: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(item.item.assetName)
                .resizable()
                .renderingMode(.original)
                .scaledToFit()
                .frame(width: 82, height: 82)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(item.item.name.uppercased())
                        .font(IronroadStyle.gameFont(size: 16))
                        .foregroundStyle(IronroadStyle.figure)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Text(item.item.rarity.rawValue.uppercased())
                        .font(.system(size: 8, weight: .heavy))
                        .tracking(0.7)
                        .foregroundStyle(IronroadStyle.header)
                }

                Text("+5% CHEST XP · BARBELL EXERCISES")
                    .font(.system(size: 9, weight: .heavy))
                    .tracking(0.45)
                    .foregroundStyle(IronroadStyle.progress)

                Text(item.item.lore)
                    .font(.system(size: 10))
                    .foregroundStyle(IronroadStyle.muted)
                    .lineLimit(2)

                Button(action: toggle) {
                    Text(
                        isUpdating
                            ? "UPDATING…"
                            : item.isEquipped ? "UNEQUIP" : "PICK UP & EQUIP"
                    )
                    .font(IronroadStyle.gameFont(size: 12))
                    .foregroundStyle(IronroadStyle.cream)
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .background(
                        item.isEquipped
                            ? IronroadStyle.inset
                            : IronroadStyle.selectedTile
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 2)
                            .stroke(IronroadStyle.phoneBronze, lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
                .disabled(isUpdating)
                .accessibilityLabel(
                    item.isEquipped
                        ? "Unequip \(item.item.name)"
                        : "Equip \(item.item.name)"
                )
                .accessibilityValue(isUpdating ? "Updating" : "")
                .accessibilityHint(
                    item.isEquipped
                        ? "Removes the Chest XP bonus"
                        : "Adds five percent Chest XP on barbell exercises"
                )
                .accessibilityIdentifier("phone.equipment.weapon.toggle")
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stoneSurface(
            IronroadStyle.phoneWell,
            border: item.isEquipped
                ? IronroadStyle.progress
                : IronroadStyle.phoneBronze,
            cornerRadius: 5,
            seed: 5_125,
            shadow: true
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.equipment.weapon.panel")
    }
}

private struct PhoneInventoryItemSlot: View {
    let item: OwnedEquipmentItemPayload

    var body: some View {
        Image(item.item.assetName)
            .resizable()
            .renderingMode(.original)
            .scaledToFit()
            .padding(5)
            .aspectRatio(1, contentMode: .fit)
            .skillTileSurface(
                colour: item.isEquipped
                    ? IronroadStyle.selectedTile
                    : IronroadStyle.well,
                seed: 5_299,
                cornerCut: 6
            )
            .overlay(alignment: .bottomTrailing) {
                if item.isEquipped {
                    Text("E")
                        .font(.system(size: 9, weight: .black))
                        .foregroundStyle(IronroadStyle.progress)
                        .padding(5)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                "Backpack slot 1, \(item.item.name)"
                    + (item.isEquipped ? ", equipped" : "")
            )
            .accessibilityIdentifier("phone.inventory.slot.1.ironbound-barbell")
    }
}

private struct PhoneEmptyInventorySlot: View {
    let index: Int

    var body: some View {
        ZStack {
            SkillTileShape(cornerCut: 6)
                .fill(IronroadStyle.inset)

            Circle()
                .stroke(IronroadStyle.subdued.opacity(0.14), lineWidth: 1)
                .frame(width: 28, height: 28)
        }
        .aspectRatio(1, contentMode: .fit)
        .skillTileSurface(
            colour: IronroadStyle.well,
            seed: UInt64(5_300 + index),
            cornerCut: 6
        )
        .accessibilityHidden(true)
    }
}

private enum PhoneWornSlot: String, CaseIterable, Identifiable {
    case head
    case cape
    case neck
    case ammunition
    case weapon
    case body
    case shield
    case legs
    case hands
    case feet
    case ring

    var id: Self { self }
    var seed: UInt64 { UInt64(Self.allCases.firstIndex(of: self) ?? 0) + 5_400 }

    var fullName: String {
        switch self {
        case .ammunition: "Ammunition"
        default: rawValue.capitalized
        }
    }

    var position: CGPoint {
        switch self {
        case .head: CGPoint(x: 0.50, y: 0.107)
        case .cape: CGPoint(x: 0.28, y: 0.299)
        case .neck: CGPoint(x: 0.50, y: 0.299)
        case .ammunition: CGPoint(x: 0.72, y: 0.299)
        case .weapon: CGPoint(x: 0.20, y: 0.489)
        case .body: CGPoint(x: 0.50, y: 0.489)
        case .shield: CGPoint(x: 0.80, y: 0.489)
        case .legs: CGPoint(x: 0.50, y: 0.686)
        case .hands: CGPoint(x: 0.20, y: 0.882)
        case .feet: CGPoint(x: 0.50, y: 0.882)
        case .ring: CGPoint(x: 0.80, y: 0.882)
        }
    }

    var assetName: String {
        switch self {
        case .head: "EquipmentHead"
        case .cape: "EquipmentCape"
        case .neck: "EquipmentNeck"
        case .ammunition: "EquipmentAmmunition"
        case .weapon: "EquipmentWeapon"
        case .body: "EquipmentBody"
        case .shield: "EquipmentShield"
        case .legs: "EquipmentLegs"
        case .hands: "EquipmentHands"
        case .feet: "EquipmentFeet"
        case .ring: "EquipmentRing"
        }
    }

    static let railSegments: [EquipmentRailSegment] = [
        segment(.head, .neck),
        segment(.cape, .neck),
        segment(.neck, .ammunition),
        segment(.neck, .body),
        segment(.weapon, .body),
        segment(.body, .shield),
        segment(.weapon, .hands),
        segment(.body, .legs),
        segment(.shield, .ring),
        segment(.legs, .feet)
    ]

    private static func segment(
        _ start: PhoneWornSlot,
        _ end: PhoneWornSlot
    ) -> EquipmentRailSegment {
        EquipmentRailSegment(start: start.position, end: end.position)
    }
}

#if canImport(PreviewsMacros)
    #Preview("Adventurer summary") {
        ZStack {
            IronroadStyle.background.ignoresSafeArea()
            PhoneAdventurerSummaryCard(
                totalLevel: PreviewSkillState.totalLevel,
                fitnessLevel: PreviewSkillState.fitnessLevel,
                skillCount: PreviewSkillState.skills.count,
                equippedWeapon: PhoneEquipmentViewModel.preview().equippedWeapon,
                openWornEquipment: {}
            )
            .padding(14)
        }
    }

    #Preview("Worn equipment") {
        NavigationStack {
            PhoneEquipmentScreen(viewModel: .preview())
        }
    }

    #Preview("Inventory weapon") {
        NavigationStack {
            PhoneInventoryScreen(viewModel: .preview(equipped: false))
        }
    }
#endif
