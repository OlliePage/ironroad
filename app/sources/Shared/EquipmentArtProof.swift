#if DEBUG
import Foundation
import IronroadCore
import SwiftUI

/// Local appearance review only. It never constructs an owned item or a reward.
struct EquipmentArtProof: View {
    nonisolated static let launchArgument = "--ironroad-equipment-art-proof"
    nonisolated static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains(launchArgument) }

    private var selectedID: String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "--ironroad-equipment-art-item"),
              arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    private var assets: [EquipmentArtAsset] {
        guard let selectedID else { return EquipmentArtAsset.allCases }
        return EquipmentArtAsset(rawValue: selectedID).map { [$0] } ?? []
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text("Artwork preview")
                    .font(IronroadStyle.gameFont(size: 24))
                    .foregroundStyle(IronroadStyle.figure)
                if assets.isEmpty {
                    Text("Unknown artwork").accessibilityIdentifier("equipment.art-proof.unknown")
                }
                ForEach(assets) { asset in
                    preview(asset)
                }
                Text("Appearance only")
                    .font(.caption).foregroundStyle(IronroadStyle.muted)
            }
            .padding(12)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(IronroadStyle.cream)
        .background(IronroadStyle.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("equipment.art-proof")
    }

    private func preview(_ asset: EquipmentArtAsset) -> some View {
        VStack(spacing: 12) {
            Text(asset.name)
                .font(.headline)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            #if os(watchOS)
            sample(asset, size: 76)
            HStack(alignment: .bottom, spacing: 20) {
                sample(asset, size: 25)
                sample(asset, size: 31)
            }
            #else
            sample(asset, size: 240)
            HStack(alignment: .bottom, spacing: 16) {
                sample(asset, size: 32)
                sample(asset, size: 48)
                sample(asset, size: 64)
            }
            #endif
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 8).fill(IronroadStyle.inset))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(IronroadStyle.phoneBronze, lineWidth: 1))
        .containerIdentifier("equipment.art-proof.\(asset.id)")
    }

    private func sample(_ asset: EquipmentArtAsset, size: CGFloat) -> some View {
        VStack(spacing: 4) {
            ItemArtwork(itemID: asset.itemID).frame(width: size, height: size)
            Text("\(Int(size)) pt").font(.caption2).foregroundStyle(IronroadStyle.muted)
        }
    }
}

/// The same made-up season on the Friends page, a visit and a rest.
enum RookSample {
    static let startingLevels = FriendLevels(levelsBySkill: Dictionary(uniqueKeysWithValues:
        zip(Skill.allCases, [69, 81, 74, 64, 54, 64, 73, 72, 76, 1, 72, 1, 1, 1, 1])))

    /// Append one sample to friends/rival/portrait. The ordinary empty
    /// opponent still starts at Sam's levels, with no items from Sam's bag.
    static func season(_ words: Set<String>) -> RivalSeason {
        let levels: FriendLevels
        if words.contains("starter") {
            levels = FriendLevels(levelsBySkill: [:])
        } else if !words.isDisjoint(with: ["mixed", "endgame", "trained"]) {
            let level = words.contains("mixed") ? 80 : 99
            levels = FriendLevels(levelsBySkill: Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) }))
        } else {
            levels = startingLevels
        }
        var season = RivalCareer(seed: 3, daysPerWeek: 1, weeklyXP: 0, levels: levels.skills, difficulty: .normal).season
        if words.contains("mixed") {
            season.equipped = ["plate_helm", "blackiron_cuirass", "plate_greaves", "blackiron_gauntlets",
                               "plate_sabatons", "reeve_hammer", "basalt_tower_shield"]
        } else if words.contains("endgame") {
            season.equipped = OutfitLadder.live.pieces(in: .end).map { $0.id.rawValue } + ["ironbound_barbell"]
        } else if words.contains("first-find") {
            season.equipped = ["lotus_band"]
        } else if words.contains("abbey") {
            season.equipped = ["abbey_cowl", "leather_jerkin", "abbey_handwraps"]
            if words.contains("barbell") { season.equipped.append("ironbound_barbell") }
        } else if words.contains("wrist") {
            season.equipped = ["leather_palm_guards"]
        } else if words.contains("barbell") {
            season.equipped = ["ironbound_barbell"]
        }
        return season
    }

    static func outfit(_ arguments: [String]) -> RivalSeason? {
        let prefix = "--rook-outfit="
        guard let option = arguments.first(where: { $0.hasPrefix(prefix) }) else { return nil }
        return season(Set(option.dropFirst(prefix.count).split(separator: "/").map(String.init)))
    }

    /// Supply --rook-visit=road, yard or inn to either device's visitor proof.
    static func visit(_ arguments: [String], grade: RandomEventLampGrade, now: Date) -> RandomEventPayload? {
        let prefix = "--rook-visit="
        guard let option = arguments.first(where: { $0.hasPrefix(prefix) }),
              let scene = RookVisit.Scene(rawValue: String(option.dropFirst(prefix.count))) else { return nil }
        let rival: RookVisit
        if scene == .road {
            rival = RookVisit(name: "Rook", race: .init(kind: .running, metres: 2_000, seconds: 680))
        } else {
            let round = RookVisit.Round(kilograms: 60, reps: 8, roll: 12, sides: 20, xp: 124)
            rival = RookVisit(name: "Rook", templateID: "79D0BB3A", lift: "Bench Press",
                              rounds: Array(repeating: round, count: 3), usual: 350,
                              callback: scene == .inn ? "Best of five?" : nil)
        }
        return RandomEventPayload(id: 1, visitorID: .rook, templateID: .rookMatch, params: .init(target: rival.target),
            conditionText: rival.task, pitch: .atLevel, targetLevel: 1, lampGrade: grade, cosmeticAlreadyOwned: false,
            arrivedAt: now.addingTimeInterval(-3_600), departsAt: now.addingTimeInterval(7 * 86_400),
            completedAt: nil, reward: [.init(itemID: grade.itemID.rawValue, quantity: 1)], rewardWorkoutID: nil,
            progress: rival.progress, rook: rival)
    }
}
#endif
