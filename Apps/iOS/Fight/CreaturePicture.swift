import SwiftUI
import UIKit

/// A creature as it is drawn, doing one thing. One that nobody has drawn yet is
/// the plain shape of somebody.
struct CreaturePicture: View {
    /// `Species.art`.
    let art: String
    var posture = FightPosture.guarding
    /// The colour of a plain shape.
    var tint = IronroadStyle.subdued
    /// Nothing is known of it yet, so of a drawing too only the shape is shown.
    var isUnknown = false

    var body: some View {
        if let name = CreatureDrawing.name(of: art, posture, isDrawn: { UIImage(named: $0) != nil }) {
            Image(name)
                .renderingMode(isUnknown ? .template : .original)
                .resizable()
                .scaledToFit()
                .foregroundStyle(tint)
        } else {
            PixelIcon(rows: FightPixelArt.enemySilhouette)
                .foregroundStyle(tint)
        }
    }

    /// Whether it has a drawing for each thing it does.
    static func isPosed(_ art: String) -> Bool {
        CreatureDrawing.isPosed(art, isDrawn: { UIImage(named: $0) != nil })
    }
}
