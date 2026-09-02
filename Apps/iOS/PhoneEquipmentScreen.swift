import FitnessXPCore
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
                            .foregroundStyle(FitnessXPStyle.decayText)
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
            FitnessXPStyle.background.ignoresSafeArea()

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
                        FitnessXPStyle.phoneFrame,
                        border: FitnessXPStyle.phoneBevelDark,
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
        .toolbarBackground(FitnessXPStyle.phoneRail, for: .navigationBar)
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
                    .font(FitnessXPStyle.gameFont(size: 23))
                    .foregroundStyle(FitnessXPStyle.figure)
                    .shadow(color: .black, radius: 0, x: 1, y: 1)
                Text("\(viewModel.state.items.count) OF \(slotCount) SLOTS USED")
                    .font(.system(size: 9, weight: .heavy))
                    .tracking(0.8)
                    .foregroundStyle(FitnessXPStyle.header)
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .stoneSurface(
            FitnessXPStyle.phoneRail,
            border: FitnessXPStyle.phoneBronze,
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
                        .font(FitnessXPStyle.gameFont(size: 17))
                        .foregroundStyle(FitnessXPStyle.cream)
                    Text(
                        viewModel.isLoading
                            ? "Checking the server-backed drop ledger…"
                            : "The Ironbound Barbell can drop from scored workouts. Higher base XP improves the roll, up to 25%."
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(FitnessXPStyle.muted)
                    .multilineTextAlignment(.center)

                    if let errorMessage = viewModel.errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(FitnessXPStyle.decayText)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity)
                .stoneSurface(
                    FitnessXPStyle.well,
                    border: FitnessXPStyle.skillBevelShade,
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

    init(
        totalLevel: Int?,
        fitnessLevel: Int?,
        skillCount: Int,
        equippedWeapon: OwnedEquipmentItemPayload?,
        openWornEquipment: @escaping () -> Void
    ) {
        self.totalLevel = totalLevel
        self.fitnessLevel = fitnessLevel
        self.skillCount = skillCount
        self.equippedWeapon = equippedWeapon
        self.openWornEquipment = openWornEquipment
    }

    var body: some View {
        HStack(spacing: 11) {
            PhoneCompactAvatarStage(equippedWeapon: equippedWeapon)
                .frame(width: 99, height: 128)

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("ADVENTURER")
                            .font(FitnessXPStyle.gameFont(size: 18))
                            .foregroundStyle(FitnessXPStyle.cream)
                        Text("\(skillCount) SKILLS")
                            .font(.system(size: 8, weight: .heavy))
                            .tracking(0.8)
                            .foregroundStyle(FitnessXPStyle.header)
                    }

                    Spacer(minLength: 6)

                    VStack(alignment: .trailing, spacing: -1) {
                        Text("TOTAL LEVEL")
                            .font(.system(size: 8, weight: .heavy))
                            .tracking(0.65)
                            .foregroundStyle(FitnessXPStyle.header)
                        Text(display(totalLevel))
                            .font(FitnessXPStyle.gameFont(size: 28))
                            .foregroundStyle(FitnessXPStyle.figure)
                            .contentTransition(.numericText())
                            .shadow(color: .black, radius: 0, x: 1, y: 1)
                    }
                }

                HStack(spacing: 5) {
                    Text("FITNESS")
                        .font(.system(size: 8, weight: .heavy))
                        .tracking(0.7)
                        .foregroundStyle(FitnessXPStyle.header)
                    Text(display(fitnessLevel))
                        .font(FitnessXPStyle.gameFont(size: 16))
                        .foregroundStyle(FitnessXPStyle.figure)
                }

                Spacer(minLength: 0)

                Button(action: openWornEquipment) {
                    HStack(spacing: 7) {
                        PixelIcon(rows: InterfacePixelArt.wornEquipment)
                            .frame(width: 22, height: 22)

                        VStack(alignment: .leading, spacing: 0) {
                            Text("WORN EQUIPMENT")
                                .font(FitnessXPStyle.gameFont(size: 13))
                                .foregroundStyle(FitnessXPStyle.cream)
                            Text(
                                equippedWeapon?.item.name.uppercased()
                                    ?? "NO DROPS EQUIPPED"
                            )
                                .font(.system(size: 7, weight: .heavy))
                                .tracking(0.45)
                                .foregroundStyle(FitnessXPStyle.subdued)
                        }

                        Spacer(minLength: 2)

                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .black))
                            .foregroundStyle(FitnessXPStyle.header)
                    }
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(FitnessXPStyle.inset)
                    .overlay {
                        RoundedRectangle(cornerRadius: 2)
                            .stroke(FitnessXPStyle.phoneBevelDark, lineWidth: 1)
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
            FitnessXPStyle.phoneFrame,
            border: FitnessXPStyle.phoneBronze,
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
struct PhoneAdventurerAvatar: View {
    let equipmentLayers: [PhoneAdventurerAvatarLayer]
    let petLayer: PhoneAdventurerAvatarLayer?

    init(
        equipmentLayers: [PhoneAdventurerAvatarLayer] = [],
        petLayer: PhoneAdventurerAvatarLayer? = nil
    ) {
        self.equipmentLayers = equipmentLayers
        self.petLayer = petLayer
    }

    var body: some View {
        ZStack {
            PixelIcon(rows: InterfacePixelArt.adventurer)

            ForEach(equipmentLayers) { layer in
                PixelIcon(rows: layer.rows)
            }

            if let petLayer {
                PixelIcon(rows: petLayer.rows)
            }
        }
        .aspectRatio(20.0 / 24.0, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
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

    var body: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 4)
                .fill(FitnessXPStyle.inset)

            Ellipse()
                .fill(.black.opacity(0.55))
                .frame(width: 68, height: 11)
                .blur(radius: 1.5)
                .padding(.bottom, 7)

            PhoneAdventurerAvatar()
                .frame(width: 72, height: 106)
                .padding(.bottom, 10)

            if let equippedWeapon {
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
                .stroke(FitnessXPStyle.phoneBevelDark, lineWidth: 2)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 4)
                .inset(by: 2)
                .stroke(FitnessXPStyle.phoneBronze.opacity(0.4), lineWidth: 1)
        }
        .overlay(alignment: .bottomTrailing) {
            VStack(spacing: -1) {
                PixelIcon(rows: InterfacePixelArt.pet)
                    .saturation(0)
                    .opacity(0.18)
                    .frame(width: 20, height: 20)
                Text("PET")
                    .font(FitnessXPStyle.gameFont(size: 7))
                    .foregroundStyle(FitnessXPStyle.subdued.opacity(0.55))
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
                .font(FitnessXPStyle.gameFont(size: 16))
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
            .font(FitnessXPStyle.gameFont(size: 21))
            .foregroundStyle(EquipmentSurfacePalette.bonusHeading)
            .shadow(color: .black.opacity(0.72), radius: 0, x: 1, y: 1)
            .lineLimit(2)
    }

    private var availabilityLabel: some View {
        Text(equippedWeapon == nil ? "NONE ACTIVE" : "1 ACTIVE")
            .font(FitnessXPStyle.gameFont(size: 10))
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
                .font(FitnessXPStyle.gameFont(size: 12))
                .tracking(0.18)
                .foregroundStyle(EquipmentSurfacePalette.inscription)
                .lineLimit(1)
                .minimumScaleFactor(0.82)

            Spacer(minLength: 3)

            Text(percentage.map { "+\($0)%" } ?? "—")
                .font(FitnessXPStyle.gameFont(size: 16))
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
                        .font(FitnessXPStyle.gameFont(size: 16))
                        .foregroundStyle(FitnessXPStyle.figure)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Text(item.item.rarity.rawValue.uppercased())
                        .font(.system(size: 8, weight: .heavy))
                        .tracking(0.7)
                        .foregroundStyle(FitnessXPStyle.header)
                }

                Text("+5% CHEST XP · BARBELL EXERCISES")
                    .font(.system(size: 9, weight: .heavy))
                    .tracking(0.45)
                    .foregroundStyle(FitnessXPStyle.progress)

                Text(item.item.lore)
                    .font(.system(size: 10))
                    .foregroundStyle(FitnessXPStyle.muted)
                    .lineLimit(2)

                Button(action: toggle) {
                    Text(
                        isUpdating
                            ? "UPDATING…"
                            : item.isEquipped ? "UNEQUIP" : "PICK UP & EQUIP"
                    )
                    .font(FitnessXPStyle.gameFont(size: 12))
                    .foregroundStyle(FitnessXPStyle.cream)
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .background(
                        item.isEquipped
                            ? FitnessXPStyle.inset
                            : FitnessXPStyle.selectedTile
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 2)
                            .stroke(FitnessXPStyle.phoneBronze, lineWidth: 1)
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
            FitnessXPStyle.phoneWell,
            border: item.isEquipped
                ? FitnessXPStyle.progress
                : FitnessXPStyle.phoneBronze,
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
                    ? FitnessXPStyle.selectedTile
                    : FitnessXPStyle.well,
                seed: 5_299,
                cornerCut: 6
            )
            .overlay(alignment: .bottomTrailing) {
                if item.isEquipped {
                    Text("E")
                        .font(.system(size: 9, weight: .black))
                        .foregroundStyle(FitnessXPStyle.progress)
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
                .fill(FitnessXPStyle.inset)

            Circle()
                .stroke(FitnessXPStyle.subdued.opacity(0.14), lineWidth: 1)
                .frame(width: 28, height: 28)
        }
        .aspectRatio(1, contentMode: .fit)
        .skillTileSurface(
            colour: FitnessXPStyle.well,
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
            FitnessXPStyle.background.ignoresSafeArea()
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
