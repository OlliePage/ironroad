import SwiftUI

/// Equipment-only materials modelled after the compact, hard-edged surfaces
/// in the classic worn-items panel. These deliberately do not reuse
/// `skillTileSurface`: the equipment sockets need a deeper rim and a cooler,
/// quieter face than the navigation and skill tiles.
enum EquipmentSurfacePalette {
    static let board = Color(equipmentRGB: 0x514B42)
    static let boardLight = Color(equipmentRGB: 0x676156)
    static let boardShade = Color(equipmentRGB: 0x302D28)
    static let keyline = Color(equipmentRGB: 0x28251F)

    static let slotKeyline = Color(equipmentRGB: 0x332F29)
    static let slotFace = Color(equipmentRGB: 0x585751)
    static let slotFaceLight = Color(equipmentRGB: 0x605F59)
    static let slotInnerEdge = Color(equipmentRGB: 0x45443F)
    static let bevelLight = Color(equipmentRGB: 0x81786A)
    static let bevelMid = Color(equipmentRGB: 0x5C574E)
    static let bevelShade = Color(equipmentRGB: 0x3A3832)
    static let slotGlyphShadow = Color(equipmentRGB: 0x151612)
    static let slotGlyphHighlight = Color(equipmentRGB: 0xAAA397)
    static let inscription = Color(equipmentRGB: 0xD8CFB6)

    static let pillarCore = Color(equipmentRGB: 0x62594C)
    static let pillarLight = Color(equipmentRGB: 0x857A68)
    static let pillarShade = Color(equipmentRGB: 0x312D26)

    static let bonusHeading = Color(equipmentRGB: 0xF2B250)
    static let bonusValue = Color(equipmentRGB: 0xE4C77C)

    static let railBed = Color(equipmentRGB: 0x1A1814)
    static let railCore = Color(equipmentRGB: 0x2D2A24)
    static let railLinkLight = Color(equipmentRGB: 0x4B463C)
    static let railLinkShade = Color(equipmentRGB: 0x15130F)
}

extension View {
    /// A neutral stone field with a hard recessed edge. Use this behind the
    /// complete equipment lattice, rather than placing the lattice on a warm
    /// card surface.
    func equipmentBoardSurface(seed: UInt64) -> some View {
        modifier(EquipmentBoardSurfaceModifier(seed: seed))
    }

    /// A five-layer, pixel-sharp socket treatment. The face begins five points
    /// inside the keyline so the bevel remains legible at 54–64 point sizes.
    func equipmentSlotSurface(seed: UInt64) -> some View {
        modifier(EquipmentSlotSurfaceModifier(seed: seed))
    }

}

/// Normalized endpoints allow the rail renderer to remain independent of the
/// private slot model in `PhoneEquipmentScreen`.
struct EquipmentRailSegment: Hashable {
    let start: CGPoint
    let end: CGPoint

    init(start: CGPoint, end: CGPoint) {
        self.start = start
        self.end = end
    }
}

/// A dark woven connector rather than a dashed vector line. Place it before
/// the slot cards in the lattice ZStack so every rail terminates beneath a rim.
struct EquipmentRailLayer: View {
    let segments: [EquipmentRailSegment]

    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: true) { context, size in
            for segment in segments {
                draw(segment, in: size, context: &context)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(
        _ segment: EquipmentRailSegment,
        in size: CGSize,
        context: inout GraphicsContext
    ) {
        let start = point(segment.start, in: size)
        let end = point(segment.end, in: size)
        let dx = end.x - start.x
        let dy = end.y - start.y
        let distance = max(hypot(dx, dy), 1)
        let unit = CGVector(dx: dx / distance, dy: dy / distance)
        let normal = CGVector(dx: -unit.dy, dy: unit.dx)

        var bed = Path()
        bed.move(to: start)
        bed.addLine(to: end)
        context.stroke(
            bed,
            with: .color(EquipmentSurfacePalette.railBed),
            style: StrokeStyle(lineWidth: 9, lineCap: .butt)
        )
        context.stroke(
            bed,
            with: .color(EquipmentSurfacePalette.railCore),
            style: StrokeStyle(lineWidth: 6, lineCap: .butt)
        )

        // Short alternating diagonals read as interlocked links at phone scale.
        var offset: CGFloat = 2.5
        var linkIndex = 0
        while offset < distance - 2 {
            let centre = CGPoint(
                x: start.x + unit.dx * offset,
                y: start.y + unit.dy * offset
            )
            let lean: CGFloat = linkIndex.isMultiple(of: 2) ? 1 : -1
            let along: CGFloat = 1.65
            let across: CGFloat = 2.05

            var link = Path()
            link.move(
                to: CGPoint(
                    x: centre.x - unit.dx * along - normal.dx * across * lean,
                    y: centre.y - unit.dy * along - normal.dy * across * lean
                )
            )
            link.addLine(
                to: CGPoint(
                    x: centre.x + unit.dx * along + normal.dx * across * lean,
                    y: centre.y + unit.dy * along + normal.dy * across * lean
                )
            )
            context.stroke(
                link,
                with: .color(EquipmentSurfacePalette.railLinkShade),
                style: StrokeStyle(lineWidth: 2, lineCap: .square)
            )

            var glint = link
            glint = glint.applying(CGAffineTransform(translationX: -0.55, y: -0.55))
            context.stroke(
                glint,
                with: .color(EquipmentSurfacePalette.railLinkLight.opacity(0.5)),
                style: StrokeStyle(lineWidth: 0.8, lineCap: .square)
            )

            offset += 5
            linkIndex += 1
        }
    }

    private func point(_ normalizedPoint: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(
            x: normalizedPoint.x * size.width,
            y: normalizedPoint.y * size.height
        )
    }
}

/// An equipment-only inner jamb. Combined with the app shell's slim outer
/// rail it gives this destination the substantial cabinet sides of the
/// reference interface without changing navigation geometry elsewhere.
struct PhoneEquipmentCabinetPillar: View {
    var isTrailing = false

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Rectangle()
                    .fill(EquipmentSurfacePalette.keyline)

                Rectangle()
                    .inset(by: 1)
                    .fill(
                        LinearGradient(
                            stops: pillarStops,
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )

                EquipmentStoneMottle(seed: isTrailing ? 7_102 : 7_101, density: 48)
                    .padding(.horizontal, 3)

                Canvas(opaque: false, rendersAsynchronously: true) { context, size in
                    let seamStride: CGFloat = 48
                    var seamY: CGFloat = 0

                    while seamY <= size.height {
                        context.fill(
                            Path(CGRect(x: 1, y: seamY, width: size.width - 2, height: 2)),
                            with: .color(EquipmentSurfacePalette.keyline.opacity(0.88))
                        )
                        context.fill(
                            Path(CGRect(x: 2, y: seamY + 2, width: size.width - 4, height: 1)),
                            with: .color(EquipmentSurfacePalette.bevelLight.opacity(0.34))
                        )
                        seamY += seamStride
                    }

                    for x in [CGFloat(5), size.width - 6] {
                        context.fill(
                            Path(CGRect(x: x, y: 2, width: 1, height: size.height - 4)),
                            with: .color(EquipmentSurfacePalette.bevelShade.opacity(0.9))
                        )
                    }
                }
            }
            .overlay {
                Rectangle()
                    .inset(by: 1)
                    .stroke(EquipmentSurfacePalette.bevelLight.opacity(0.26), lineWidth: 1)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var pillarStops: [Gradient.Stop] {
        let left = EquipmentSurfacePalette.pillarShade
        let centre = EquipmentSurfacePalette.pillarCore
        let glint = EquipmentSurfacePalette.pillarLight.opacity(0.7)

        if isTrailing {
            return [
                .init(color: left, location: 0),
                .init(color: centre, location: 0.36),
                .init(color: glint, location: 0.72),
                .init(color: left, location: 1)
            ]
        }

        return [
            .init(color: left, location: 0),
            .init(color: glint, location: 0.28),
            .init(color: centre, location: 0.64),
            .init(color: left, location: 1)
        ]
    }
}

/// An eight-sided rectangle with compact 45-degree clipped corners.
struct EquipmentChamferedRectangle: InsettableShape {
    let cornerCut: CGFloat
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let bounds = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard bounds.width > 0, bounds.height > 0 else { return Path() }

        let cut = min(
            max(0, cornerCut - insetAmount * 0.42),
            min(bounds.width, bounds.height) / 2
        )

        return Path { path in
            path.move(to: CGPoint(x: bounds.minX + cut, y: bounds.minY))
            path.addLine(to: CGPoint(x: bounds.maxX - cut, y: bounds.minY))
            path.addLine(to: CGPoint(x: bounds.maxX, y: bounds.minY + cut))
            path.addLine(to: CGPoint(x: bounds.maxX, y: bounds.maxY - cut))
            path.addLine(to: CGPoint(x: bounds.maxX - cut, y: bounds.maxY))
            path.addLine(to: CGPoint(x: bounds.minX + cut, y: bounds.maxY))
            path.addLine(to: CGPoint(x: bounds.minX, y: bounds.maxY - cut))
            path.addLine(to: CGPoint(x: bounds.minX, y: bounds.minY + cut))
            path.closeSubpath()
        }
    }

    func inset(by amount: CGFloat) -> EquipmentChamferedRectangle {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}

private struct EquipmentBoardSurfaceModifier: ViewModifier {
    let seed: UInt64

    func body(content: Content) -> some View {
        let shape = EquipmentChamferedRectangle(cornerCut: 5)

        content
            .background {
                ZStack {
                    shape.fill(EquipmentSurfacePalette.keyline)
                    shape.inset(by: 1).fill(EquipmentSurfacePalette.boardShade)
                    shape.inset(by: 2).fill(EquipmentSurfacePalette.board)
                    EquipmentHardBevel(cornerCut: 5, outerInset: 1, innerInset: 3)
                    EquipmentStoneMottle(seed: seed, density: 62)
                        .clipShape(shape.inset(by: 3))
                }
            }
            .clipShape(shape)
    }
}

private struct EquipmentSlotSurfaceModifier: ViewModifier {
    let seed: UInt64

    func body(content: Content) -> some View {
        let shape = EquipmentChamferedRectangle(cornerCut: 7)
        let face = shape.inset(by: 5)

        content
            .background {
                ZStack {
                    shape.fill(EquipmentSurfacePalette.slotKeyline)
                    shape.inset(by: 1).fill(EquipmentSurfacePalette.bevelShade)
                    shape.inset(by: 2).fill(EquipmentSurfacePalette.bevelMid)

                    EquipmentHardBevel(cornerCut: 7, outerInset: 1.5, innerInset: 5)

                    face.fill(EquipmentSurfacePalette.slotFace)
                    face.fill(
                        LinearGradient(
                            colors: [
                                EquipmentSurfacePalette.slotFaceLight.opacity(0.45),
                                .clear,
                                .black.opacity(0.11)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    EquipmentStoneMottle(seed: seed, density: 24)
                        .clipShape(face)
                    face.stroke(EquipmentSurfacePalette.slotInnerEdge, lineWidth: 1)
                }
            }
            .clipShape(shape)
    }
}

/// Discrete polygons produce the stepped lighting of a raster UI. A gradient
/// stroke cannot create the same readable top-left ledge at these sizes.
private struct EquipmentHardBevel: View {
    let cornerCut: CGFloat
    let outerInset: CGFloat
    let innerInset: CGFloat

    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: true) { context, size in
            let outer = CGRect(origin: .zero, size: size)
                .insetBy(dx: outerInset, dy: outerInset)
            let inner = CGRect(origin: .zero, size: size)
                .insetBy(dx: innerInset, dy: innerInset)
            guard inner.width > 0, inner.height > 0 else { return }

            let outerPoints = vertices(in: outer, cut: cornerCut - outerInset * 0.42)
            let innerPoints = vertices(in: inner, cut: cornerCut - innerInset * 0.42)

            // Top, upper-left chamfer and left are the illuminated faces.
            for edge in [0, 6, 7] {
                context.fill(
                    band(edge: edge, outer: outerPoints, inner: innerPoints),
                    with: .color(EquipmentSurfacePalette.bevelLight)
                )
            }

            // Right, lower-right chamfer and bottom are the recessed faces.
            for edge in [2, 3, 4] {
                context.fill(
                    band(edge: edge, outer: outerPoints, inner: innerPoints),
                    with: .color(EquipmentSurfacePalette.bevelShade)
                )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func vertices(in rect: CGRect, cut: CGFloat) -> [CGPoint] {
        let safeCut = max(0, min(cut, min(rect.width, rect.height) / 2))
        return [
            CGPoint(x: rect.minX + safeCut, y: rect.minY),
            CGPoint(x: rect.maxX - safeCut, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY + safeCut),
            CGPoint(x: rect.maxX, y: rect.maxY - safeCut),
            CGPoint(x: rect.maxX - safeCut, y: rect.maxY),
            CGPoint(x: rect.minX + safeCut, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY - safeCut),
            CGPoint(x: rect.minX, y: rect.minY + safeCut)
        ]
    }

    private func band(
        edge: Int,
        outer: [CGPoint],
        inner: [CGPoint]
    ) -> Path {
        let next = (edge + 1) % outer.count
        return Path { path in
            path.move(to: outer[edge])
            path.addLine(to: outer[next])
            path.addLine(to: inner[next])
            path.addLine(to: inner[edge])
            path.closeSubpath()
        }
    }
}

/// Sparse, quantized clusters reproduce compressed stone/cloth texture without
/// making the board look dusty. Coordinates and sizes are integral on purpose.
private struct EquipmentStoneMottle: View {
    let seed: UInt64
    let density: CGFloat

    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: true) { context, size in
            var random = EquipmentSurfaceRandom(seed: seed)
            let count = max(18, Int((size.width * size.height) / density))

            for index in 0..<count {
                let x = floor(random.unit * size.width)
                let y = floor(random.unit * size.height)
                let width = floor(1 + random.unit * 5)
                let height = floor(1 + random.unit * 3)
                let light = index.isMultiple(of: 4)
                let colour = light
                    ? Color.white.opacity(0.032)
                    : Color.black.opacity(0.052)

                context.fill(
                    Path(CGRect(x: x, y: y, width: width, height: height)),
                    with: .color(colour)
                )

                if index.isMultiple(of: 7) {
                    context.fill(
                        Path(
                            CGRect(
                                x: x + width,
                                y: y + max(1, height - 1),
                                width: max(1, width / 2),
                                height: 1
                            )
                        ),
                        with: .color(colour)
                    )
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct EquipmentSurfaceRandom {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    var unit: CGFloat {
        mutating get {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return CGFloat(Double(state >> 11) / Double(1 << 53))
        }
    }
}

private extension Color {
    init(equipmentRGB value: UInt32) {
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}
