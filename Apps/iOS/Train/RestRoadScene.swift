import IronroadCore
import SwiftUI

/// How a painting of the road fills a view: it stands on the foot, and what
/// does not fit is cut from the sky.
struct RestRoadLayout: Equatable {
    enum Painting: Equatable {
        case tall, wide

        /// In its own pixels.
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

        /// What stands or lies on the road before a set, and where.
        func pieces(_ kit: LiftKit) -> [(name: String, frame: CGRect)] {
            switch kit {
            case .stretching: [("Standing", standing)]
            case .clear: [("Sitting", sitting)]
            case .barbell: [("Sitting", sitting), ("Barbell", barbell)]
            case .dumbbells: [("Sitting", sitting), ("Dumbbells", dumbbells)]
            }
        }
    }

    let painting: Painting
    /// Points to one of the painting's pixels.
    let scale: CGFloat
    /// The painting's top left corner in the view.
    let origin: CGPoint

    static func make(size: CGSize) -> RestRoadLayout {
        let painting: Painting = size.width >= size.height ? .wide : .tall
        let whole = painting.size, scale = max(size.width / whole.width, size.height / whole.height)
        let seen = size.width / scale, middle = (whole.width - seen) / 2
        // The wide one's figure sits near its right edge, so a view that is
        // not as wide as the painting looks further to the right.
        let left = painting == .wide ? max(0, middle, 356 - seen) : middle
        return RestRoadLayout(painting: painting, scale: scale,
                              origin: CGPoint(x: -left * scale, y: size.height - whole.height * scale))
    }

    func frame(of piece: CGRect) -> CGRect {
        CGRect(x: origin.x + piece.minX * scale, y: origin.y + piece.minY * scale, width: piece.width * scale, height: piece.height * scale)
    }
}

/// The painted road in the light of the moment, with the player's figure and
/// what the next set is loaded with.
struct RestRoadScene: View {
    let kit: LiftKit
    /// 0 is night and 1 is day.
    let light: Double

    var body: some View {
        GeometryReader { proxy in
            let layout = RestRoadLayout.make(size: proxy.size)
            let blend = RestRoad.blend(light)
            ZStack(alignment: .topLeading) {
                lit(blend) { index in Image("\(layout.painting.name)\(index)").resizable().interpolation(.none) }
                    .modifier(Placed(frame: layout.frame(of: CGRect(origin: .zero, size: layout.painting.size))))
                ForEach(layout.painting.pieces(kit), id: \.name) { piece in
                    let frame = layout.frame(of: piece.frame)
                    lit(blend) { index in
                        // Nine frames stand one under another in the file, one for each light.
                        Image("\(layout.painting.name)\(piece.name)").resizable().interpolation(.none)
                            .frame(width: frame.width, height: frame.height * 9)
                            .offset(y: -frame.height * CGFloat(index))
                            .frame(width: frame.width, height: frame.height, alignment: .top)
                            .clipped()
                    }
                    .modifier(Placed(frame: frame))
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .clipped()
        }
    }

    /// The two lights the moment lies between, the later one over the earlier.
    private func lit(_ blend: (lower: Int, upper: Int, mix: Double), @ViewBuilder _ painted: @escaping (Int) -> some View) -> some View {
        ZStack {
            ForEach(blend.lower == blend.upper ? [blend.lower] : [blend.lower, blend.upper], id: \.self) { index in
                painted(index).opacity(index == blend.lower ? 1 : blend.mix).zIndex(Double(index))
            }
        }
    }

    private struct Placed: ViewModifier {
        let frame: CGRect
        func body(content: Content) -> some View {
            content.frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
        }
    }
}
