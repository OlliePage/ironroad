import IronroadCore
import SwiftUI

/// Server-backed worn equipment. Empty sockets remain honest; the weapon slot
/// shows the Barbell once its unique drop is terminal and equipped, and every
/// slot shows the bag's own worn kit.
struct PhoneEquipmentScreen: View {
    @ObservedObject var viewModel: PhoneEquipmentViewModel
    /// What the bag says is worn. The root owns the bag store; the screen only
    /// draws its answer and asks for a piece to come off.
    var bagWorn: [WornSlot: ItemID] = [:]
    /// What the server says the worn outfit multiplies lifting XP by.
    var liftingXPMultiplier: Double?
    /// What it says the worn Prayer and Endurance gear raises.
    var skillGear: [SkillGearBoost]?
    /// How far the held gear has worn.
    var gear: GearPayload?
    var bagIsUpdating = false
    /// Takes the bag's piece off `slot`; the sentence to show when the server refused, else nil.
    var onTakeOff: @MainActor (WornSlot) async -> String? = { _ in nil }
    var onRefreshBag: @MainActor () async -> Void = {}
    @KitKept(\.takeOffNotice) private var takeOffNotice

    private var loadout: WornLoadout {
        WornLoadout(equipment: viewModel.state, bagWorn: bagWorn, liftingXPMultiplier: liftingXPMultiplier, skillGear: skillGear)
    }

    var body: some View {
        equipmentCanvas
            .preferredColorScheme(.dark)
    }

    private var equipmentCanvas: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let gridHeight = min(358, width * 1.105)
            let slotSide = min(66, max(60, width * 0.198))
            let loadout = loadout

            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    PhoneEquipmentBonusSummary(
                        boostRows: loadout.xpBoostRows,
                        totalDefence: loadout.totalDefence
                    )
                        .padding(.horizontal, 18)
                        .padding(.vertical, 18)

                    ZStack {
                        EquipmentRailLayer(segments: PhoneWornSlot.railSegments)

                        ForEach(PhoneWornSlot.allCases) { slot in
                            PhoneWornSlotCard(
                                slot: slot,
                                occupant: slot.core.flatMap { loadout.bySlot[$0] },
                                blockedByWeaponName: slot == .shield
                                    ? PhoneShieldSlotBlock.blockingWeaponName(loadout: loadout)
                                    : nil,
                                left: slot.core.flatMap { loadout.bySlot[$0] }.flatMap { GearWear.left($0.itemID, in: gear) },
                                isUpdating: viewModel.isUpdating || bagIsUpdating,
                                onTakeOff: { occupant in takeOff(occupant, from: slot) }
                            )
                                .frame(width: slotSide, height: slotSide)
                                .position(
                                    x: width * slot.position.x,
                                    y: gridHeight * slot.position.y
                                )
                        }
                    }
                    .frame(height: gridHeight)


                    if SkillsAPIError.isNotConfiguredMessage(viewModel.errorMessage) {
                        PhoneConnectPrompt()
                            .padding(.horizontal, 18)
                            .padding(.top, 10)
                    } else if let errorMessage = viewModel.errorMessage {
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
                async let equipment: Void = viewModel.refresh()
                async let bag: Void = onRefreshBag()
                _ = await (equipment, bag)
            }
        }
        .background { PhoneDestinationBackground() }
        .containerIdentifier("phone.equipment.screen")
        .alert(InventoryCopy.kitNotChanged, isPresented: Binding(
            get: { takeOffNotice != nil },
            set: { if !$0 { $takeOffNotice.wrappedValue = nil } })) {
                Button("OK", role: .cancel) { takeOffNotice = nil }
            } message: { Text(takeOffNotice ?? "") }
    }

    private func takeOff(_ occupant: WornLoadout.Occupant, from slot: PhoneWornSlot) {
        switch occupant {
        case .barbell:
            Task { await viewModel.unequip(slot: .weapon) }
        case .bagItem:
            guard let core = slot.core else { return }
            Task { takeOffNotice = await onTakeOff(core) }
        }
    }
}

/// Pure examine content for the bag's equipment item: name, rarity, XP bonus
/// and lore, with no equip/unequip button. Reached from the bag context
/// menu's "Examine" row and from the "More items" overflow list.
struct PhoneInventoryItemDetail: View {
    @ObservedObject var viewModel: PhoneEquipmentViewModel
    let copyID: String
    let bag: InventoryBag
    var body: some View {
        ScrollView {
            if let item = viewModel.item(copyID: copyID) {
                let itemID = ItemID(rawValue: item.item.id.rawValue)
                PhoneEquipmentItemPanel(item: item, left: GearWear.left(itemID, in: bag.gear))
                    .padding(8)
                GearRepairPanel(bag: bag, itemID: itemID)
                    .padding(8)
            }
            if SkillsAPIError.isNotConfiguredMessage(viewModel.errorMessage) {
                PhoneConnectPrompt().padding(8)
            } else if let error = viewModel.errorMessage {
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
    @Environment(\.ownBody) private var traveller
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
    }

    @ViewBuilder private var pixelArtBody: some View {
        if equipmentLayers.isEmpty, petLayer == nil {
            EquippedPortrait(traveller: traveller ?? OwnBody(levels: [:]), worn: [:])
        } else {
            layeredPixelBody
        }
    }

    private var layeredPixelBody: some View {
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
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { value in
                    // Accumulates from wherever the avatar already faced,
                    // not from yaw 0 every time a new drag starts.
                    yawIndex = yawIndexAtDragStart + Int(value.translation.width / Metrics.pointsPerYawStep)
                }
                .onEnded { _ in yawIndexAtDragStart = yawIndex }
        )
    }

    private func configureAnimator(bake: LoadedBake) {
        guard let clip = bake.atlas.clip(named: "idle_stand") else { return }
        animator.play(clip: clip, onComplete: onClipComplete)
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

            // Only the front study needs an item badge. A bake contains its kit.
            if let equippedWeapon, bake == nil {
                Image(equippedWeapon.item.assetName)
                    .resizable()
                    .renderingMode(.original)
                    .scaledToFit()
                    .frame(width: 23, height: 23)
                    .background(.black.opacity(0.8), in: Circle())
                    .offset(x: 25, y: -7)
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
        }
    }
}

struct PhoneWornSlotCard: View {
    let slot: PhoneWornSlot
    let occupant: WornLoadout.Occupant?
    var blockedByWeaponName: String? = nil
    /// What the piece has left, drawn on it.
    var left: Int? = nil
    var isUpdating: Bool = false
    /// How far the piece, and the grey picture of an empty place, stand in from the socket's edge.
    var pieceInset: CGFloat = 4
    var emptyInset: CGFloat = 10
    /// Faint while the piece is in the player's hand, or not yet said to be on.
    var pieceOpacity: Double = 1
    var onTakeOff: ((WornLoadout.Occupant) -> Void)? = nil

    private var isBlocked: Bool { blockedByWeaponName != nil }

    var body: some View {
        Group {
            if let occupant {
                switch occupant {
                case .barbell(let item):
                    Image(item.item.assetName)
                        .resizable()
                        .renderingMode(.original)
                        .scaledToFit()
                        .padding(pieceInset)
                        .opacity(pieceOpacity)
                case .bagItem(let itemID):
                    ItemArtwork(itemID: itemID, fit: .slot)
                        .padding(pieceInset)
                        .opacity(pieceOpacity)
                }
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
                    .padding(emptyInset)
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
        .gearLeft(occupant == nil ? nil : left, size: 13)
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
            guard let occupant, !isUpdating, let onTakeOff else { return }
            onTakeOff(occupant)
        }
        .containerIdentifier("phone.equipment.slot.\(slot.rawValue)")
    }
}

/// Whether a two-handed weapon blocks the shield slot, and its name for the
/// slot's note. Kept as a pure function so this is unit-testable
/// without constructing `PhoneWornSlotCard` or a view hierarchy.
enum PhoneShieldSlotBlock {
    static func blockingWeaponName(loadout: WornLoadout) -> String? {
        // A shield already on is never shown as blocked; the server would not have allowed both.
        guard loadout.bySlot[.shield] == nil else { return nil }
        return loadout.twoHandedWeaponName
    }
}

struct PhoneEquipmentBonusSummary: View {
    let boostRows: [EquipmentBoostSummary.Row]
    let totalDefence: Int
    var rowSize: CGFloat = 12
    var countSize: CGFloat = 10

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

            if totalDefence > 0 {
                Text("DEFENCE \(totalDefence)")
                    .font(IronroadStyle.gameFont(size: 16))
                    .foregroundStyle(EquipmentSurfacePalette.bonusHeading)
                    .shadow(color: .black.opacity(0.6), radius: 0, x: 1, y: 1)
                    .lineLimit(1)
                    .accessibilityIdentifier("phone.equipment.defence")
            }

            Text("SKILL XP BOOSTS")
                .font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(EquipmentSurfacePalette.bonusHeading)
                .shadow(color: .black.opacity(0.6), radius: 0, x: 1, y: 1)
                .lineLimit(1)

            if boostRows.isEmpty {
                Text("No skill XP boosts equipped.")
                    .font(IronroadStyle.gameFont(size: rowSize))
                    .foregroundStyle(EquipmentSurfacePalette.inscription)
            } else {
                ForEach(Array(boostRows.enumerated()), id: \.offset) { index, row in
                    HStack(alignment: .top, spacing: 8) {
                        Text(row.text)
                            .font(IronroadStyle.gameFont(size: rowSize))
                            .foregroundStyle(EquipmentSurfacePalette.bonusValue)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityIdentifier("phone.equipment.boost.\(index)")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var bonusHeading: some View {
        Text("EQUIPMENT BONUSES")
            .font(IronroadStyle.gameFont(size: 21))
            .foregroundStyle(EquipmentSurfacePalette.bonusHeading)
            .shadow(color: .black.opacity(0.72), radius: 0, x: 1, y: 1)
            .lineLimit(2)
    }

    private var availabilityLabel: some View {
        Text(boostRows.isEmpty ? "NONE ACTIVE" : "\(boostRows.count) ACTIVE")
            .font(IronroadStyle.gameFont(size: countSize))
            .tracking(0.8)
            .foregroundStyle(EquipmentSurfacePalette.inscription)
            .lineLimit(1)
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
    }
}

private struct PhoneEquipmentItemPanel: View {
    let item: OwnedEquipmentItemPayload
    let left: Int?

    var body: some View {
        HStack(spacing: 12) {
            Image(item.item.assetName)
                .resizable()
                .renderingMode(.original)
                .scaledToFit()
                .gearLeft(left, size: 0)
                .frame(width: 82, height: 82)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(PhoneBagItemDetail.title(ItemID(rawValue: item.item.id.rawValue), left: left).uppercased())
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

                ForEach(EquipmentBoostSummary.rows(equippedItems: [item.item]), id: \.text) { boost in
                    Text(boost.text.uppercased())
                        .font(IronroadStyle.font(.label, size: 12))
                        .lineLimit(2)
                        .tracking(0.45)
                        .foregroundStyle(IronroadStyle.progress)
                }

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
        .containerIdentifier("phone.equipment.weapon.panel")
    }
}

enum PhoneWornSlot: String, CaseIterable, Identifiable {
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
    /// Same raw values as the core slot (its doc says this enum must match it).
    var core: WornSlot? { WornSlot(rawValue: rawValue) }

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
            let settings = ConnectionSettings.preview()
            PhoneInventoryScreen(bag: InventoryBag(
                viewModel: .preview(equipped: false), skills: .preview(), settings: settings,
                lampSpends: PhoneLampSpendBook(settings: settings), clueScrolls: PhoneClueScrollStore(settings: settings),
                place: .standalone))
        }
    }
#endif
