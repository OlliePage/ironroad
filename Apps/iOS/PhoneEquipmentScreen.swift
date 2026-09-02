import FitnessXPCore
import SwiftUI

/// The future-facing worn-equipment destination.
///
/// The first release has no drop ledger, so every socket is deliberately
/// empty and no bonuses are calculated. The layout can accept real equipment
/// later without changing the base adventurer artwork.
struct PhoneEquipmentScreen: View {
    @ObservedObject var viewModel: SkillGridViewModel

    var body: some View {
        ZStack {
            FitnessXPStyle.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 12) {
                    profileHeader
                    wornEquipmentPanel
                    emptyState
                    inactiveBonuses
                }
                .frame(maxWidth: 440)
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 30)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Worn Equipment")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(FitnessXPStyle.phoneRail, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .preferredColorScheme(.dark)
    }

    private var profileHeader: some View {
        HStack(spacing: 0) {
            PhoneEquipmentHeadline(
                label: "TOTAL LEVEL",
                value: String(viewModel.totalLevel)
            )

            Rectangle()
                .fill(FitnessXPStyle.phoneBevelDark)
                .frame(width: 1, height: 42)

            PhoneEquipmentHeadline(
                label: "FITNESS",
                value: String(viewModel.fitnessLevel)
            )
        }
        .padding(.vertical, 10)
        .stoneSurface(
            FitnessXPStyle.phoneRail,
            border: FitnessXPStyle.phoneBronze,
            cornerRadius: 4,
            seed: 5_000,
            shadow: true
        )
    }

    private var wornEquipmentPanel: some View {
        VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("WORN EQUIPMENT")
                    .font(FitnessXPStyle.gameFont(size: 19))
                    .foregroundStyle(FitnessXPStyle.cream)

                Spacer()

                Text("0 / \(PhoneWornSlot.allCases.count)")
                    .font(.system(size: 9, weight: .heavy, design: .monospaced))
                    .foregroundStyle(FitnessXPStyle.header)
            }
            .padding(.horizontal, 4)

            GeometryReader { proxy in
                let width = proxy.size.width
                let height = proxy.size.height

                ZStack {
                    PhoneAvatarStage()
                        .frame(width: min(152, width * 0.43), height: 224)
                        .position(x: width / 2, y: height * 0.52)

                    ForEach(PhoneWornSlot.allCases) { slot in
                        PhoneWornSlotCard(slot: slot)
                            .frame(width: 54, height: 54)
                            .position(
                                x: width * slot.position.x,
                                y: height * slot.position.y
                            )
                    }
                }
            }
            .frame(height: 350)
            .accessibilityElement(children: .contain)
        }
        .padding(10)
        .stoneSurface(
            FitnessXPStyle.phoneFrame,
            border: FitnessXPStyle.phoneBevelDark,
            cornerRadius: 6,
            seed: 5_010,
            shadow: true
        )
    }

    private var emptyState: some View {
        HStack(alignment: .top, spacing: 10) {
            PixelIcon(rows: InterfacePixelArt.pack)
                .saturation(0)
                .opacity(0.58)
                .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 3) {
                Text("NO DROPS EQUIPPED")
                    .font(FitnessXPStyle.gameFont(size: 16))
                    .foregroundStyle(FitnessXPStyle.cream)
                Text("Equipment rewards are not live yet. Empty sockets are shown so future drops have an honest home.")
                    .font(.system(size: 12))
                    .foregroundStyle(FitnessXPStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .stoneSurface(
            FitnessXPStyle.well,
            border: FitnessXPStyle.skillBevelShade,
            cornerRadius: 4,
            seed: 5_020
        )
    }

    private var inactiveBonuses: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("EQUIPMENT BONUSES")
                    .font(FitnessXPStyle.gameFont(size: 16))
                    .foregroundStyle(FitnessXPStyle.cream)
                Spacer()
                Text("INACTIVE")
                    .font(.system(size: 9, weight: .heavy))
                    .tracking(0.8)
                    .foregroundStyle(FitnessXPStyle.subdued)
            }

            Rectangle()
                .fill(FitnessXPStyle.phoneBevelDark)
                .frame(height: 1)

            ForEach(
                ["WORKOUT XP EFFICIENCY", "DROP LUCK", "LAMP LUCK"],
                id: \.self
            ) { label in
                HStack {
                    Text(label)
                        .font(.system(size: 9, weight: .heavy))
                        .tracking(0.55)
                        .foregroundStyle(FitnessXPStyle.header)
                    Spacer()
                    Text("—")
                        .font(FitnessXPStyle.gameFont(size: 16))
                        .foregroundStyle(FitnessXPStyle.subdued)
                }
            }

            Text("No item modifies XP, scoring, or drop rolls until the server-side drop table is live.")
                .font(.system(size: 12))
                .foregroundStyle(FitnessXPStyle.muted)
        }
        .padding(12)
        .stoneSurface(
            FitnessXPStyle.inset,
            border: FitnessXPStyle.phoneBevelDark,
            cornerRadius: 3,
            seed: 5_030
        )
        .accessibilityElement(children: .combine)
    }
}

/// An honest RuneScape-style backpack while the reward system is absent.
struct PhoneInventoryScreen: View {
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
                            PhoneEmptyInventorySlot(index: index)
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
        }
        .navigationTitle("Inventory")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(FitnessXPStyle.phoneRail, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .preferredColorScheme(.dark)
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
                Text("0 OF \(slotCount) SLOTS USED")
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
    }

    private var inventoryMessage: some View {
        VStack(spacing: 5) {
            Text("YOUR BACKPACK IS EMPTY")
                .font(FitnessXPStyle.gameFont(size: 17))
                .foregroundStyle(FitnessXPStyle.cream)
            Text("No item-drop system is active. Nothing has been lost or hidden.")
                .font(.system(size: 12))
                .foregroundStyle(FitnessXPStyle.muted)
                .multilineTextAlignment(.center)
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

/// Compact profile module intended for the space immediately below Skills.
/// It is fully live for levels but explicit about the absent reward systems.
struct PhoneAdventurerSummaryCard: View {
    let totalLevel: Int?
    let fitnessLevel: Int?
    let skillCount: Int
    let openWornEquipment: () -> Void

    init(
        totalLevel: Int?,
        fitnessLevel: Int?,
        skillCount: Int,
        openWornEquipment: @escaping () -> Void
    ) {
        self.totalLevel = totalLevel
        self.fitnessLevel = fitnessLevel
        self.skillCount = skillCount
        self.openWornEquipment = openWornEquipment
    }

    var body: some View {
        HStack(spacing: 11) {
            PhoneCompactAvatarStage()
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
                            Text("NO DROPS EQUIPPED")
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
                .accessibilityValue("No drops equipped")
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
            PixelIcon(rows: PhoneAdventurerPixelArt.base)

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

private struct PhoneEquipmentHeadline: View {
    let label: String
    let value: String

    var body: some View {
        VStack(spacing: 1) {
            Text(label)
                .font(.system(size: 8, weight: .heavy))
                .tracking(0.7)
                .foregroundStyle(FitnessXPStyle.header)
            Text(value)
                .font(FitnessXPStyle.gameFont(size: 24))
                .foregroundStyle(FitnessXPStyle.figure)
                .shadow(color: .black, radius: 0, x: 1, y: 1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct PhoneAvatarStage: View {
    var body: some View {
        VStack(spacing: 1) {
            Spacer(minLength: 4)

            PhoneAdventurerAvatar()
                .frame(width: 104, height: 166)

            Ellipse()
                .fill(.black.opacity(0.55))
                .frame(width: 92, height: 13)
                .blur(radius: 2)
                .offset(y: -8)

            Text("BASE APPEARANCE")
                .font(.system(size: 7, weight: .heavy))
                .tracking(0.7)
                .foregroundStyle(FitnessXPStyle.subdued)
                .offset(y: -3)
        }
        .padding(8)
        .background(FitnessXPStyle.inset)
        .overlay {
            RoundedRectangle(cornerRadius: 4)
                .stroke(FitnessXPStyle.phoneBevelDark, lineWidth: 2)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 4)
                .inset(by: 2)
                .stroke(FitnessXPStyle.phoneBronze.opacity(0.35), lineWidth: 1)
        }
    }
}

private struct PhoneCompactAvatarStage: View {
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

    var body: some View {
        VStack(spacing: 1) {
            ZStack {
                Circle()
                    .stroke(FitnessXPStyle.subdued.opacity(0.22), lineWidth: 1)
                Circle()
                    .fill(FitnessXPStyle.phoneBevelDark.opacity(0.42))
                    .padding(5)
            }
            .frame(width: 20, height: 20)
            Text(slot.label)
                .font(FitnessXPStyle.gameFont(size: 8))
                .foregroundStyle(FitnessXPStyle.header)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .skillTileSurface(
            colour: FitnessXPStyle.well,
            seed: slot.seed,
            cornerCut: 5
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(slot.fullName) slot, empty")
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Backpack slot \(index + 1), empty")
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

    var label: String {
        switch self {
        case .ammunition: "AMMO"
        case .weapon: "WEAPON"
        case .shield: "SHIELD"
        default: rawValue.uppercased()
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
        case .head: CGPoint(x: 0.50, y: 0.085)
        case .cape: CGPoint(x: 0.10, y: 0.19)
        case .neck: CGPoint(x: 0.90, y: 0.19)
        case .ammunition: CGPoint(x: 0.10, y: 0.39)
        case .weapon: CGPoint(x: 0.90, y: 0.39)
        case .body: CGPoint(x: 0.10, y: 0.59)
        case .shield: CGPoint(x: 0.90, y: 0.59)
        case .legs: CGPoint(x: 0.10, y: 0.79)
        case .hands: CGPoint(x: 0.90, y: 0.79)
        case .feet: CGPoint(x: 0.38, y: 0.93)
        case .ring: CGPoint(x: 0.62, y: 0.93)
        }
    }
}

private enum PhoneAdventurerPixelArt {
    /// Neutral tunic, shorts and boots. These are the permanent base pixels;
    /// equipment art should be transparent at every unaffected coordinate.
    static let base = [
        "....................",
        ".......kkkkkk.......",
        "......kbbbbbbk......",
        ".....kbbbbbbbbk.....",
        ".....kbttttttbk.....",
        ".....kttkttkttk.....",
        ".....kttttttttk.....",
        "......kttTTttk......",
        ".......kkkkkk.......",
        ".....kkkkkkkkkk.....",
        "...kkTggggggggTkk...",
        "...kTTggggggggTTk...",
        "...kTTggggggggTTk...",
        "....kkggggggggkk....",
        ".....kggggggggk.....",
        ".....kggggggggk.....",
        ".....kkDDDDDDkk.....",
        "......kDDDDDDk......",
        "......kk....kk......",
        ".....kTTk..kTTk.....",
        ".....kTTk..kTTk.....",
        ".....kTTk..kTTk.....",
        "....kkDDk..kDDkk....",
        "....kDDDD..DDDDk...."
    ]
}

#if canImport(PreviewsMacros)
    #Preview("Adventurer summary") {
        ZStack {
            FitnessXPStyle.background.ignoresSafeArea()
            PhoneAdventurerSummaryCard(
                totalLevel: PreviewSkillState.totalLevel,
                fitnessLevel: PreviewSkillState.fitnessLevel,
                skillCount: PreviewSkillState.skills.count,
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

    #Preview("Empty inventory") {
        NavigationStack {
            PhoneInventoryScreen()
        }
    }
#endif
