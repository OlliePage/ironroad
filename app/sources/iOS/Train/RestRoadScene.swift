import IronroadCore
import SwiftUI

/// How a painting of the road fills a view: it stands on the foot, and what
/// does not fit is cut from the sky. A view a little larger than the painting
/// has its edge carried on.
struct RestRoadLayout: Equatable {
    enum Painting: Equatable {
        case tall, wide

        /// Logical coordinates shared by the scenery and each fitted pose.
        var size: CGSize { self == .tall ? CGSize(width: 201, height: 300) : CGSize(width: 398, height: 278) }
        var name: String { self == .tall ? "RestRoadTall" : "RestRoadWide" }
        fileprivate var sitting: CGRect {
            self == .tall ? CGRect(x: 145, y: 158, width: 49, height: 65) : CGRect(x: 300, y: 156, width: 50, height: 86)
        }
        fileprivate var standing: CGRect {
            self == .tall ? CGRect(x: 94, y: 151, width: 46, height: 84) : CGRect(x: 262, y: 136, width: 62, height: 113)
        }
        fileprivate var barbell: CGRect {
            self == .tall ? CGRect(x: 34, y: 231, width: 155, height: 36) : CGRect(x: 126, y: 211, width: 167, height: 39)
        }
        fileprivate var dumbbells: CGRect {
            self == .tall ? CGRect(x: 53, y: 228, width: 115, height: 37) : CGRect(x: 145, y: 212, width: 126, height: 40)
        }

        /// Outwards from here on the bar's left end, and between the bar's two rows in the middle.
        private var sleeve: (inner: CGFloat, height: CGFloat, mirror: CGFloat) { self == .tall ? (28, 31, 154) : (33, 37, 166) }

        private func plate(_ kilograms: Double) -> (name: String, size: CGSize) {
            let isTall = self == .tall
            return switch kilograms {
            case 20: ("Plate20", isTall ? CGSize(width: 6, height: 31) : CGSize(width: 7, height: 36))
            case 10: ("Plate10", isTall ? CGSize(width: 5, height: 23) : CGSize(width: 6, height: 28))
            case 5: ("Plate5", isTall ? CGSize(width: 4, height: 17) : CGSize(width: 5, height: 20))
            case 2.5: ("Plate25", isTall ? CGSize(width: 3, height: 13) : CGSize(width: 4, height: 15))
            default: ("Plate125", isTall ? CGSize(width: 3, height: 10) : CGSize(width: 3, height: 12))
            }
        }

        /// The plates of one end and their mirror images on the other, as close as the boards have them.
        private func loaded(_ plates: [Double]) -> [Piece] {
            var edge = sleeve.inner, left: [(name: String, frame: CGRect)] = []
            for (index, kilograms) in plates.enumerated() {
                let plate = plate(kilograms)
                let gap: CGFloat = index == 0 || self == .wide && kilograms == 10 && plates[index - 1] == 20 ? 0
                    : self == .tall && kilograms == 1.25 ? 3 : 1
                edge -= gap + plate.size.width
                left.append((plate.name, CGRect(origin: CGPoint(x: edge, y: ((sleeve.height - plate.size.height) / 2).rounded(.down)), size: plate.size)))
            }
            // A heavy bar's plates begin further in, so that the last one is still on it.
            let further = max(0, 5 - edge)
            return left.flatMap { plate in
                let near = plate.frame.offsetBy(dx: further, dy: 0)
                let far = CGRect(x: sleeve.mirror - near.maxX, y: near.minY, width: near.width, height: near.height)
                return [Piece(name: plate.name, frame: near.offsetBy(dx: barbell.minX, dy: barbell.minY)),
                        Piece(name: plate.name, frame: far.offsetBy(dx: barbell.minX, dy: barbell.minY), isMirrored: true)]
            }
        }

        /// What stands or lies on the road before a set, and where. `plates`
        /// are those of one side of the bar, heaviest first.
        func pieces(_ kit: LiftKit, plates: [Double]) -> [Piece] {
            switch kit {
            case .stretching: [Piece(name: "Standing", frame: standing)]
            case .clear: [Piece(name: "Sitting", frame: sitting)]
            case .barbell: [Piece(name: "Sitting", frame: sitting), Piece(name: "Barbell", frame: barbell)] + loaded(plates)
            case .dumbbells: [Piece(name: "Sitting", frame: sitting), Piece(name: "Dumbbells", frame: dumbbells)]
            }
        }
    }

    struct Piece: Equatable {
        let name: String
        let frame: CGRect
        var isMirrored = false
    }

    let painting: Painting
    /// Points to one of the painting's pixels.
    let scale: CGFloat
    /// The painting's top left corner in the view.
    let origin: CGPoint

    static func make(size: CGSize, displayScale: CGFloat) -> RestRoadLayout {
        let painting: Painting = size.width >= size.height ? .wide : .tall
        let whole = painting.size, least = max(size.width / whole.width, size.height / whole.height) * displayScale
        // Each of the painting's pixels covers a whole number of the screen's, or some come out wider than others.
        // The nearest number may leave the view a little short (`carriedOn`), but by no more than 4 in 100.
        let nearest = max(1, least.rounded()), pixels = nearest < least * 0.96 ? nearest + 1 : nearest
        let scale = pixels / displayScale, seen = size.width / scale, middle = (whole.width - seen) / 2
        // A view that is not as wide as the painting keeps the milestone whole at its left. The figure sits near
        // the right edge, and where there is no room for both the view looks further to the right.
        let edges: (stone: CGFloat, figure: CGFloat) = painting == .wide ? (6, 354) : (4, 196)
        let left = max(0, min(middle, edges.stone), edges.figure - seen), foot = (size.height * displayScale - 0.02).rounded(.up)
        return RestRoadLayout(painting: painting, scale: scale, origin: CGPoint(
            x: -(left * pixels).rounded() / displayScale, y: (foot - whole.height * pixels) / displayScale))
    }

    /// The painting once more, turned over as in a mirror, and the part of it that shows.
    struct Copy: Equatable {
        let frame: CGRect
        let seen: CGRect
        let isMirrored: Bool
        let isUpsideDown: Bool
    }

    /// Where the painting ends short of the view, at the right or over the sky, its last pixels go on
    /// from there the other way round. So no edge shows, and every one of them is as large as the rest.
    func carriedOn(over size: CGSize) -> [Copy] {
        let whole = frame(of: CGRect(origin: .zero, size: painting.size)), view = CGRect(origin: .zero, size: size)
        return [(true, false), (false, true), (true, true)].compactMap { isMirrored, isUpsideDown in
            let frame = whole.offsetBy(dx: isMirrored ? whole.width : 0, dy: isUpsideDown ? -whole.height : 0), seen = frame.intersection(view)
            return seen.width > 0.01 && seen.height > 0.01 ? Copy(frame: frame, seen: seen, isMirrored: isMirrored, isUpsideDown: isUpsideDown) : nil
        }
    }

    func frame(of piece: CGRect) -> CGRect {
        CGRect(x: origin.x + piece.minX * scale, y: origin.y + piece.minY * scale, width: piece.width * scale, height: piece.height * scale)
    }
}

/// The painted road in the light of the moment, with the player's figure and
/// what the next set is loaded with.
struct RestRoadScene: View {
    let workout: LiveWorkout
    /// 0 is night and 1 is day.
    let light: Double
    @Environment(\.displayScale) private var displayScale
    @Environment(\.ownBody) private var ownBody

    var body: some View {
        GeometryReader { proxy in
            let layout = RestRoadLayout.make(size: proxy.size, displayScale: displayScale)
            let kit = workout.nextKit ?? .clear
            let plates = workout.nextPlates
            let wide = layout.painting == .wide
            let portrait = RestPortrait(ownBody, wide: wide, standing: kit == .stretching, light: light)
            let hasIron = (kit == .barbell || kit == .dumbbells) && RestIron.paint != nil
            let blend = RestRoad.blend(light)
            let pose = layout.painting.name + (kit == .stretching ? "Standing" : "Sitting")
            WardrobeFigures(poses: portrait == nil ? [pose] : []) { dressed in
                ZStack(alignment: .topLeading) {
                    RestValley(road: layout.painting.name, light: light)
                        .modifier(Placed(frame: layout.frame(of: CGRect(origin: .zero, size: layout.painting.size))))
                    ForEach(Array(layout.carriedOn(over: proxy.size).enumerated()), id: \.offset) { _, copy in
                        RestValley(road: layout.painting.name, light: light)
                            .frame(width: copy.frame.width, height: copy.frame.height)
                            .scaleEffect(x: copy.isMirrored ? -1 : 1, y: copy.isUpsideDown ? -1 : 1)
                            .offset(x: copy.frame.minX - copy.seen.minX, y: copy.frame.minY - copy.seen.minY)
                            .frame(width: copy.seen.width, height: copy.seen.height, alignment: .topLeading)
                            .clipped()
                            .modifier(Placed(frame: copy.seen))
                    }
                    if let portrait {
                        portrait.modifier(Placed(frame: layout.frame(of: portrait.frame)))
                    }
                    if hasIron {
                        let one = workout.current.flatMap { workout.block($0.block) }.map { LiftKit.isOneDumbbell(templateID: $0.templateID) } ?? false
                        RestIron(wide: wide, plates: plates, bells: kit == .barbell ? 0 : (one ? 1 : 2), light: light)
                            .modifier(Placed(frame: layout.frame(of: CGRect(origin: .zero, size: layout.painting.size))))
                    }
                    // Keep the original renderer for outfits without a painting or a missing weights sheet.
                    let pieces = layout.painting.pieces(hasIron ? .clear : kit, plates: plates).dropFirst(portrait == nil ? 0 : 1)
                    ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                        let name = "\(layout.painting.name)\(piece.name)"
                        let figure = BodyArtBook.drawings[name] == nil ? nil : (dressed[name] ?? OwnBodyArt.shipped.figure(name, of: ownBody))
                        let place = layout.frame(of: piece.frame), frame = (figure?.box(place) ?? place).onWholePixels(displayScale)
                        lit(blend) { index in
                            if let figure {
                                Image(uiImage: figure.drawings[index]).resizable().interpolation(.high)
                            } else {
                                // Nine frames stand one under another in the file, one for each light.
                                Image(name).resizable().interpolation(.high)
                                    .frame(width: frame.width, height: frame.height * 9)
                                    .offset(y: -frame.height * CGFloat(index))
                                    .frame(width: frame.width, height: frame.height, alignment: .top)
                                    .clipped()
                                    .scaleEffect(x: piece.isMirrored ? -1 : 1)
                            }
                        }
                        .modifier(Placed(frame: frame))
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            }
            .clipped()
        }
    }

    /// The two lights the moment lies between, as much of each as there should
    /// be. One laid over the other would show a see-through shadow twice.
    private func lit(_ blend: (lower: Int, upper: Int, mix: Double), @ViewBuilder _ painted: @escaping (Int) -> some View) -> some View {
        ZStack {
            ForEach(blend.lower == blend.upper ? [blend.lower] : [blend.lower, blend.upper], id: \.self) { index in
                painted(index).opacity(index == blend.lower ? 1 - blend.mix : blend.mix).blendMode(.plusLighter)
            }
        }
        .compositingGroup()
    }

    private struct Placed: ViewModifier {
        let frame: CGRect
        func body(content: Content) -> some View {
            content.frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
        }
    }
}

private extension CGRect {
    /// Or the edge of one frame of a picture shows a line of the frame beside it.
    func onWholePixels(_ scale: CGFloat) -> CGRect {
        func whole(_ value: CGFloat) -> CGFloat { (value * scale).rounded() / scale }
        return CGRect(x: whole(minX), y: whole(minY), width: whole(maxX) - whole(minX), height: whole(maxY) - whole(minY))
    }
}
