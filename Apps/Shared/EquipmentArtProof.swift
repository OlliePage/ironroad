#if DEBUG
import Foundation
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
                    .accessibilityAddTraits(.isHeader)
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
                .accessibilityAddTraits(.isHeader)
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
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("equipment.art-proof.\(asset.id)")
    }

    private func sample(_ asset: EquipmentArtAsset, size: CGFloat) -> some View {
        VStack(spacing: 4) {
            ItemArtwork(itemID: asset.itemID).frame(width: size, height: size)
            Text("\(Int(size)) pt").font(.caption2).foregroundStyle(IronroadStyle.muted)
        }
    }
}
#endif
