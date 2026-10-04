import IronroadCore
import Testing
import UIKit

@testable import Ironroad

/// A fragment with no picture falls back to the bronze cardboard box
/// (TestFlight, 1 October 2026: "Poor image placeholder needs art work").
@Suite("Fragment artwork")
struct FragmentArtTests {
    private static var fragments: [ItemDefinition] {
        ItemCatalog.all.filter { $0.kind == .fragment }
    }

    @Test("Every fragment resolves to a real picture in the app bundle, not the shippingbox fallback",
          arguments: fragments)
    func fragmentHasRealArt(item: ItemDefinition) throws {
        let name = try #require(
            ItemArtworkAsset.name(for: item.id, imageExists: { UIImage(named: $0) != nil }),
            "no artwork for \(item.id.rawValue)")
        #expect(name == "Item_\(item.id.rawValue)")
    }

    @Test("The catalogue still holds the three fragments the art was chosen for")
    func threeFragmentsExist() {
        #expect(Self.fragments.map(\.id.rawValue).sorted()
                == ["fragment_ash_icons", "fragment_iron_frame", "fragment_moor_palette"])
    }
}
