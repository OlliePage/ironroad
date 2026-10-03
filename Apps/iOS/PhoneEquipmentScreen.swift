import IronroadCore
import SwiftUI

/// Server-backed worn equipment. Empty sockets remain honest. Each slot shows
/// what the bag reports worn there (`PUT /bag/worn/:slot`, audit F34), and the
/// weapon slot also the legacy Ironbound Barbell once it is equipped.
struct PhoneEquipmentScreen: View {
    @ObservedObject var viewModel: PhoneEquipmentViewModel
    @ObservedObject var bagStore: PhoneBagStore

    private var isUpdating: Bool { viewModel.isUpdating || bagStore.isUpdating }

    var body: some View {
        equipmentCanvas
            .preferredColorScheme(.dark)
    }

    private var equipmentCanvas: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let gridHeight = min(358, width * 1.105)
            let slotSide = min(66, max(60, width * 0.198))
            let contents = PhoneWornSlotContent.resolve(
                legacyWeapon: viewModel.equippedWeapon, worn: bagStore.worn
            )

            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ZStack {
                        EquipmentRailLayer(segments: PhoneWornSlot.railSegments)

                        ForEach(PhoneWornSlot.allCases) { slot in
                            PhoneWornSlotCard(
                                slot: slot,
                                content: contents[slot.wornSlot],
                                blockedByWeaponName: slot == .shield
                                    ? PhoneShieldSlotBlock.blockingWeaponName(
                                        equippedWeapon: viewModel.equippedWeapon,
                                        wornWeapon: contents[.weapon]
                                      )
                                    : nil,
                                isUpdating: isUpdating,
                                onUnequip: removeAction(contents[slot.wornSlot], from: slot.wornSlot)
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

                    if let errorMessage = viewModel.errorMessage ?? bagStore.wearErrorMessage {
                        Text(errorMessage)
                            .font(IronroadStyle.font(.body))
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
            .refreshable {
                await viewModel.refresh()
                await bagStore.refresh()
            }
        }
        .background { PhoneDestinationBackground() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(equipmentAccessibilityLabel)
        .accessibilityIdentifier("phone.equipment.screen")
    }

    /// Counts every filled slot, not only the weapon.
    private var equipmentAccessibilityLabel: String {
        let contents = PhoneWornSlotContent.resolve(legacyWeapon: viewModel.equippedWeapon, worn: bagStore.worn)
        let filled = PhoneWornSlot.allCases.compactMap { slot in
            contents[slot.wornSlot].map { "\($0.name), \(slot.fullName.lowercased())." }
        }
        let summary = "Worn equipment. \(filled.count) of \(PhoneWornSlot.allCases.count) slots equipped."
        return ([summary] + filled).joined(separator: " ")
    }

    private func removeAction(_ content: PhoneWornSlotContent?, from slot: WornSlot) -> (() -> Void)? {
        guard let content else { return nil }
        return { Task { await remove(content, from: slot) } }
    }

    /// Takes a slot's item off through the route that put it on. Either write
    /// can change the other's slots (the Barbell shares the weapon and shield
    /// slots with bag weapons and shields), so both are read again after.
    private func remove(_ content: PhoneWornSlotContent, from slot: WornSlot) async {
        switch content {
        case .legacy: await viewModel.unequip(slot: .weapon)
        case .catalogue: await bagStore.wear(itemID: nil, slot: slot)
        }
        await viewModel.refresh()
        await bagStore.refresh()
    }
}

/// What one worn slot shows (audit F34): the catalogue item the bag reports
/// worn there, or, in the weapon slot, the legacy Ironbound Barbell. The
/// server keeps the two apart (wearing a bag weapon or shield unequips the
/// Barbell, and equipping the Barbell clears them); the Barbell wins a stale
/// overlap until both reads catch up.
enum PhoneWornSlotContent: Equatable {
    case legacy(OwnedEquipmentItemPayload)
    case catalogue(ItemDefinition)

    var itemID: ItemID {
        switch self {
        case .legacy(let owned): owned.item.id.itemID
        case .catalogue(let item): item.id
        }
    }

    var name: String {
        switch self {
        case .legacy(let owned): owned.item.name
        case .catalogue(let item): item.name
        }
    }

    var isTwoHanded: Bool { ItemCatalog.isTwoHanded(itemID) }

    static func resolve(
        legacyWeapon: OwnedEquipmentItemPayload?,
        worn: [WornSlot: ItemID]
    ) -> [WornSlot: PhoneWornSlotContent] {
        var contents: [WornSlot: PhoneWornSlotContent] = [:]
        for (slot, itemID) in worn {
            guard let item = ItemCatalog.item(itemID), item.slot == slot else { continue }
            contents[slot] = .catalogue(item)
        }
        if let legacyWeapon { contents[.weapon] = .legacy(legacyWeapon) }
        return contents
    }
}

/// Pure examine content for the bag's equipment item: name, rarity, XP bonus
/// and lore, with no equip/unequip button. Reached from the bag context
/// menu's "Examine" row and from the "More items" overflow list.
struct PhoneInventoryItemDetail: View {
    @ObservedObject var viewModel: PhoneEquipmentViewModel
    let copyID: String
    var body: some View {
        ScrollView {
            if let item = viewModel.item(copyID: copyID) {
                PhoneEquipmentItemPanel(item: item)
                    .padding(8)
            }
            if let error = viewModel.errorMessage {
                Text(error).foregroundStyle(IronroadStyle.decayText).padding(8)
            }
        }
        .navigationTitle(viewModel.item(copyID: copyID)?.item.name ?? "Item")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .phoneShellNavigationDepth(PhoneShellNavigationDepth.firstPush)
        .containerBackground(.clear, for: .navigation)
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
                            .font(IronroadStyle.font(.label, size: 12))
                            .tracking(0.8)
                            .foregroundStyle(IronroadStyle.header)
                    }

                    Spacer(minLength: 6)

                    VStack(alignment: .trailing, spacing: -1) {
                        Text("TOTAL LEVEL")
                            .font(IronroadStyle.font(.label, size: 12))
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
                    Text("POWER")
                        .font(IronroadStyle.font(.label, size: 12))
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
                                .font(IronroadStyle.font(.label, size: 12))
                                .lineLimit(1)
                                .tracking(0.45)
                                .foregroundStyle(IronroadStyle.subdued)
                        }

                        Spacer(minLength: 2)

                        PhoneLinkChevron()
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
                ItemArtwork(itemID: equippedWeapon.item.id.itemID)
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
    let content: PhoneWornSlotContent?
    var blockedByWeaponName: String? = nil
    var isUpdating: Bool = false
    var onUnequip: (() -> Void)? = nil

    private var isBlocked: Bool { blockedByWeaponName != nil }

    var body: some View {
        Group {
            if let content {
                ItemArtwork(itemID: content.itemID)
                    .padding(4)
            } else {
                Image(slot.assetName)
                    .resizable()
                    .interpolation(.none)
                    .antialiased(false)
                    .scaledToFit()
                    .saturation(0)
                    .contrast(1.04)
                    .brightness(isBlocked ? -0.22 : -0.05)
                    .opacity(isBlocked ? 0.32 : 0.56)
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
        .overlay {
            if isBlocked {
                ZStack {
                    Rectangle().fill(Color.black.opacity(0.45))
                    GeometryReader { proxy in
                        Path { path in
                            path.move(to: CGPoint(x: proxy.size.width * 0.16, y: proxy.size.height * 0.16))
                            path.addLine(to: CGPoint(x: proxy.size.width * 0.84, y: proxy.size.height * 0.84))
                        }
                        .stroke(Color.black.opacity(0.75), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    }
                    .padding(8)
                }
                .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard content != nil, !isUpdating, let onUnequip else { return }
            onUnequip()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(content != nil ? .isButton : [])
        .accessibilityHint(content != nil ? "Unequips it and returns it to your inventory" : "")
        .accessibilityAction {
            guard content != nil, !isUpdating, let onUnequip else { return }
            onUnequip()
        }
        .accessibilityIdentifier("phone.equipment.slot.\(slot.rawValue)")
    }

    private var accessibilityLabel: String {
        if let content { return "\(slot.fullName) slot, \(content.name) equipped" }
        if let blockedByWeaponName { return "Shield slot, blocked by two-handed \(blockedByWeaponName)" }
        return "\(slot.fullName) slot, empty"
    }
}

/// Whether a two-handed weapon blocks the shield slot, and its name for the
/// accessibility label. Kept as a pure function so this is unit-testable
/// without constructing `PhoneWornSlotCard` or a view hierarchy.
enum PhoneShieldSlotBlock {
    static func blockingWeaponName(
        equippedWeapon: OwnedEquipmentItemPayload?,
        wornWeapon: PhoneWornSlotContent? = nil
    ) -> String? {
        if let equippedWeapon,
           ItemCatalog.isTwoHanded(ItemID(rawValue: equippedWeapon.item.id.rawValue)) {
            return equippedWeapon.item.name
        }
        guard let wornWeapon, wornWeapon.isTwoHanded else { return nil }
        return wornWeapon.name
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

            PhoneEquipmentSkillBonusGrid(boostLines: boostLines)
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

    /// Built from the catalogue's `xpBoosts`, never from an item id
    /// (audit F36).
    private var boostLines: [EquipmentBoostLine] {
        EquipmentBoostSummary.lines(for: equippedWeapon.map { [$0.item] } ?? [])
    }

    private var bonusAccessibilityLabel: String {
        EquipmentBoostSummary.accessibilitySummary(boostLines)
    }
}

private struct PhoneEquipmentSkillBonusGrid: View {
    let boostLines: [EquipmentBoostLine]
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
                    value: EquipmentBoostSummary.rowText(for: skill, in: boostLines),
                    lines: boostLines.filter { $0.skill == skill }
                )
                    .frame(height: 20)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct PhoneEquipmentSkillBonusRow: View {
    let skill: Skill
    let value: String
    let lines: [EquipmentBoostLine]

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("\(skill.displayName.uppercased()):")
                .font(IronroadStyle.gameFont(size: 12))
                .tracking(0.18)
                .foregroundStyle(EquipmentSurfacePalette.inscription)
                .lineLimit(1)
                .minimumScaleFactor(0.82)

            Spacer(minLength: 3)

            Text(value)
                .font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(EquipmentSurfacePalette.bonusValue)
                .shadow(color: .black.opacity(0.6), radius: 0, x: 1, y: 1)
                .frame(minWidth: 21, alignment: .trailing)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            lines.isEmpty
                ? "\(skill.displayName) XP, no boost"
                : "\(skill.displayName) XP boost. " + lines.map(\.sentence).joined(separator: " ")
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

    var body: some View {
        HStack(spacing: 12) {
            ItemArtwork(itemID: item.item.id.itemID)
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
                        .font(IronroadStyle.font(.label, size: 12))
                        .lineLimit(1)
                        .tracking(0.7)
                        .foregroundStyle(IronroadStyle.header)
                }

                Text(EquipmentBoostSummary.lines(for: [item.item]).map(\.badgeText).joined(separator: "\n"))
                    .font(IronroadStyle.font(.label, size: 12))
                    .tracking(0.45)
                    .foregroundStyle(IronroadStyle.progress)

                Text(item.item.lore)
                    .font(IronroadStyle.font(.body, size: 14))
                    .foregroundStyle(IronroadStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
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

    var wornSlot: WornSlot {
        switch self {
        case .head: .head
        case .cape: .cape
        case .neck: .neck
        case .ammunition: .ammunition
        case .weapon: .weapon
        case .body: .body
        case .shield: .shield
        case .legs: .legs
        case .hands: .hands
        case .feet: .feet
        case .ring: .ring
        }
    }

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
            PhoneEquipmentScreen(viewModel: .preview(), bagStore: .preview())
        }
    }

    #Preview("Inventory weapon") {
        NavigationStack {
            let settings = ConnectionSettings.preview()
            PhoneInventoryScreen(viewModel: .preview(equipped: false), skills: .preview(), settings: settings,
                                 lampSpends: PhoneLampSpendBook(settings: settings), clueScrolls: PhoneClueScrollStore(settings: settings))
        }
    }
#endif
