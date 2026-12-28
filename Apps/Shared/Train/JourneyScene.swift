import IronroadCore
import SwiftUI

/// The road's pictures, cut up and unpacked before anything moves.
struct JourneyArt: Sendable {
    fileprivate let far: UIImage, ground: UIImage, stone: UIImage
    fileprivate let stride: [UIImage], fireworks: [UIImage]
    /// Somebody standing, above and below the waist.
    fileprivate let standing: (body: UIImage, legs: UIImage)

    /// Art pixels from the top of the figure to the waist.
    fileprivate static let waist = 27.0

    static func load() async -> JourneyArt {
        await Task.detached(priority: .userInitiated) {
            let paused = picture("TrainRunPaused")
            return JourneyArt(far: picture("TrainRunFar"), ground: picture("TrainRunGround"), stone: picture("TrainRunStone"),
                              stride: strip("TrainRunStride", of: 12), fireworks: strip("TrainRunFireworks", of: JourneyFrame.bursts.drawings),
                              standing: (cut(paused, CGRect(x: 0, y: 0, width: 72, height: waist)),
                                         cut(paused, CGRect(x: 0, y: waist, width: 72, height: 56 - waist))))
        }.value
    }

    private static func picture(_ name: String) -> UIImage {
        #if os(watchOS)
        UIImage(named: name) ?? UIImage()
        #else
        UIImage(named: name).flatMap { $0.preparingForDisplay() ?? $0 } ?? UIImage()
        #endif
    }

    private static func strip(_ name: String, of count: Int) -> [UIImage] {
        let row = picture(name), width = row.size.width / CGFloat(count)
        return (0..<count).map { cut(row, CGRect(x: CGFloat($0) * width, y: 0, width: width, height: row.size.height)) }
    }

    private static func cut(_ image: UIImage, _ box: CGRect) -> UIImage { image.cgImage?.cropping(to: box).map { UIImage(cgImage: $0) } ?? UIImage() }
}

/// One moment of a race: the road going by, you, and whoever runs with you. Any
/// moment can be drawn by itself. Everything is measured up from the bottom,
/// so a taller road shows more sky.
struct JourneyScene: View {
    let instant: RaceInstant
    var kit = JourneyKit.running
    let art: JourneyArt
    /// Any clock that runs, for those who stand and breathe.
    let second: Double
    @Environment(\.displayScale) private var displayScale

    static let ghostName = Color(hex: 0xCFE0EE)

    var body: some View {
        Canvas { context, size in
            let frame = JourneyFrame(instant, kit: kit, width: size.width, height: size.height)
            context.clip(to: Path(CGRect(origin: .zero, size: size)))
            scenery(frame, size, context)
            for stone in frame.stones { draw(stone, frame, size, context) }
            for burst in frame.fireworks {
                let side = 120 * frame.scale
                context.draw(pixels(art.fireworks[burst.drawing]),
                             in: whole(CGRect(x: burst.middle - side / 2, y: size.height - 140 * frame.scale, width: side, height: side)))
            }
            if frame.dusk > 0 { context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: 0x182041).opacity(0.6 * frame.dusk))) }
            for runner in frame.ghosts {
                var ghost = context
                ghost.opacity = 0.55
                ghost.addFilter(.colorMatrix(runner.ghost.medal?.tint ?? .ghost))
                // Out of step in this too.
                draw(runner.pose, middle: runner.middle, top: 77, breath: second + 1.1, frame, size, ghost)
            }
            for grain in frame.dust {
                let box = CGRect(x: frame.middle + grain.x * frame.scale, y: size.height - (20.5 + grain.y) * frame.scale,
                                 width: grain.size * frame.scale, height: grain.size * frame.scale)
                context.fill(Path(whole(box)), with: .color(Color(hex: 0xD9C79C).opacity(grain.opacity)))
            }
            draw(frame.you, middle: frame.middle, top: 74, breath: second, frame, size, context)
            // The wrist has a badge of its own size (`WatchRunBadge`).
            if !frame.isOnWrist { words(frame, size, context) }
        }
        .accessibilityIdentifier("train.run.road")
    }

    // MARK: - The road

    private func scenery(_ frame: JourneyFrame, _ size: CGSize, _ context: GraphicsContext) {
        // A road taller than the hills has sky above them.
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: 0x2B2B45)))
        func row(_ image: UIImage, _ length: Double, _ height: Double, top: Double, gone: Double, scale: Double) {
            var left = -gone * scale + (size.width - length * scale) / 2
            while left > 0 { left -= length * scale }
            while left < size.width {
                context.draw(pixels(image), in: whole(CGRect(x: left, y: size.height - top, width: length * scale, height: height * scale)))
                left += length * scale
            }
        }
        row(art.far, JourneyFrame.hillsLength, 180, top: frame.hillsTop, gone: frame.hills, scale: frame.hillsScale)
        row(art.ground, JourneyFrame.groundLength, 66, top: 63 * frame.scale, gone: frame.ground, scale: frame.scale)
        let shade = CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.35)
        context.fill(Path(shade), with: .linearGradient(
            Gradient(colors: [IronroadStyle.background.opacity(0.8), IronroadStyle.background.opacity(0)]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: shade.maxY)))
    }

    private func draw(_ stone: JourneyFrame.Stone, _ frame: JourneyFrame, _ size: CGSize, _ context: GraphicsContext) {
        let pixel = JourneyFrame.stoneScale(frame.scale), width = 60 * pixel, height = 84 * pixel
        // Its foot is in the grass, behind the road.
        let box = whole(CGRect(x: stone.middle - width / 2, y: size.height - 31 * frame.scale - height, width: width, height: height))
        context.draw(pixels(art.stone), in: box)
        let level = Text(verbatim: "\(stone.level)").font(IronroadStyle.gameFont(size: 21 * pixel))
        let place = CGPoint(x: box.midX, y: box.minY + 23 * pixel)
        context.draw(level.foregroundStyle(.black), at: CGPoint(x: place.x + 2, y: place.y + 2))
        context.draw(level.foregroundStyle(IronroadStyle.figure), at: place)
        let side = 18 * pixel * stone.skill.iconScale
        context.draw(Image(stone.skill.assetName).interpolation(.none),
                     in: CGRect(x: box.midX - side / 2, y: box.minY + 42 * pixel - side / 2, width: side, height: side))
    }

    /// `top` is art pixels up from the bottom of the road.
    private func draw(_ pose: JourneyFrame.Pose, middle: Double, top: Double, breath: Double, _ frame: JourneyFrame, _ size: CGSize,
                      _ context: GraphicsContext) {
        let scale = frame.scale, figure = JourneyFrame.figure
        let box = whole(CGRect(x: middle - figure.width * scale / 2, y: size.height - top * scale, width: figure.width * scale, height: figure.height * scale))
        switch pose {
        case .stride(let drawing): context.draw(pixels(art.stride[drawing]), in: box)
        case .standing:
            // Breathing: the shoulders settle by one pixel and rise again.
            let settles = breath.truncatingRemainder(dividingBy: 2.6) > 1.4 ? scale : 0, waist = JourneyArt.waist * scale
            context.draw(pixels(art.standing.legs), in: CGRect(x: box.minX, y: box.minY + waist, width: box.width, height: box.height - waist))
            context.draw(pixels(art.standing.body), in: CGRect(x: box.minX, y: box.minY + settles, width: box.width, height: waist))
        }
    }

    // MARK: - What is said on it

    private func words(_ frame: JourneyFrame, _ size: CGSize, _ context: GraphicsContext) {
        let colour = instant.gap.rounded() < 0 ? IronroadStyle.lagging : IronroadStyle.progress
        let front = instant.inFrontFor.map(FrontWords.init)
        // Not while "You're in front" is up, for they share the place.
        if let name = instant.name, front == nil, let runner = frame.ghosts.last(where: \.ghost.isMain) {
            let gap = Text(verbatim: RaceWords.gap(instant.gap)).foregroundStyle(colour)
            let badge = context.resolve(Text("\(Text(verbatim: name).foregroundStyle(Self.ghostName)) \(gap)").font(IronroadStyle.gameFont(size: 20)))
            let room = badge.measure(in: CGSize(width: size.width - 32, height: 60))
            let width = room.width + 16, left = min(max(runner.middle - width / 2, 8), size.width - 8 - width)
            let box = whole(CGRect(x: left, y: size.height - 77 * frame.scale - 24, width: width, height: room.height + 3))
            context.fill(Path(roundedRect: box, cornerRadius: 4), with: .color(IronroadStyle.background.opacity(0.77)))
            context.draw(badge, in: CGRect(x: box.minX + 8, y: box.minY + 1, width: room.width, height: room.height))
        }
        for edge in frame.edges where edge.ghost.isMain { draw(edge, size, colour, context) }
        if let front {
            var pop = context
            pop.opacity = front.opacity
            pop.translateBy(x: size.width / 2, y: size.height - 177 - front.lift)
            pop.scaleBy(x: front.scale, y: front.scale)
            let words = Text(RaceWords.inFront).font(IronroadStyle.gameFont(size: 34))
            pop.draw(words.foregroundStyle(.black), at: CGPoint(x: 3, y: 3))
            pop.draw(words.foregroundStyle(IronroadStyle.figure), at: .zero)
        }
    }

    /// Whoever is out of sight, at the side they went off.
    private func draw(_ edge: JourneyFrame.Edge, _ size: CGSize, _ colour: Color, _ context: GraphicsContext) {
        let isBehind = edge.side == .behind
        let name = context.resolve(Text(verbatim: instant.name ?? "").font(IronroadStyle.gameFont(size: 18)).foregroundStyle(Self.ghostName))
        let gap = context.resolve(Text(verbatim: RaceWords.gap(instant.gap)).font(IronroadStyle.gameFont(size: 22)).foregroundStyle(colour))
        let room = CGSize(width: size.width / 2, height: 40), first = name.measure(in: room), second = gap.measure(in: room)
        let text = max(first.width, second.width), width = 72 + text, height = 54.0
        let box = whole(CGRect(x: isBehind ? 0 : size.width - width, y: size.height - 196, width: width, height: height))
        let shape = UnevenRoundedRectangle(topLeadingRadius: isBehind ? 0 : 21, bottomLeadingRadius: isBehind ? 0 : 21,
                                           bottomTrailingRadius: isBehind ? 21 : 0, topTrailingRadius: isBehind ? 21 : 0)
        // The side at the screen's edge has no line: it is drawn past it.
        let outline = shape.path(in: CGRect(x: isBehind ? -4 : box.minX + 1, y: box.minY, width: width + 3, height: height))
        context.fill(outline, with: .color(Color(hex: 0x10161B).opacity(0.9)))
        context.stroke(outline, with: .color(Self.ghostName), lineWidth: 2)

        let middle = box.midY, tip = isBehind ? box.minX + 11 : box.maxX - 11, back = isBehind ? 6.0 : -6
        let arrow = Path { $0.addLines([CGPoint(x: tip + back, y: middle - 7), CGPoint(x: tip, y: middle), CGPoint(x: tip + back, y: middle + 7)]) }
        context.stroke(arrow, with: .color(Self.ghostName), lineWidth: 3)

        let figure = CGRect(x: isBehind ? box.minX + 26 : box.maxX - 56, y: middle - 16, width: 30, height: 32)
        var small = context
        small.clip(to: Path(figure))
        small.addFilter(.colorMatrix(edge.ghost.medal?.tint ?? .ghost))
        small.draw(pixels(art.stride[0]), in: CGRect(x: figure.minX - 21, y: figure.minY - 2, width: 72, height: 56))

        let left = isBehind ? figure.maxX + 6 : figure.minX - 6 - text, top = middle - (first.height + second.height) / 2
        func at(_ part: CGSize) -> CGFloat { isBehind ? left : left + text - part.width }
        context.draw(name, in: CGRect(origin: CGPoint(x: at(first), y: top), size: first))
        context.draw(gap, in: CGRect(origin: CGPoint(x: at(second), y: top + first.height), size: second))
    }

    private func pixels(_ image: UIImage) -> Image { Image(uiImage: image).interpolation(.none) }

    /// On the screen's own pixels, or the art would blur as it moves.
    private func whole(_ box: CGRect) -> CGRect {
        CGRect(x: (box.minX * displayScale).rounded() / displayScale, y: (box.minY * displayScale).rounded() / displayScale,
               width: box.width, height: box.height)
    }
}

extension ColorMatrix {
    /// The pale blue of a ghost that has no medal.
    static let ghost = lit(red: 1.755, green: 1.86, blue: 1.946)
}

#if os(iOS)
/// The road as it is run, thirty pictures a second.
struct TrainRunRoad: View {
    let race: RaceState
    let clock: ActiveClock
    @State private var art: JourneyArt?
    @Environment(\.workoutInstant) private var still

    var body: some View {
        ZStack(alignment: .topLeading) {
            IronroadStyle.background
            if let art {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: still != nil)) { timeline in
                    let now = still ?? timeline.date
                    ZStack(alignment: .topLeading) {
                        JourneyScene(instant: race.instant(atRaceSeconds: clock.raceSeconds(at: now)), kit: race.kit, art: art,
                                     second: now.timeIntervalSinceReferenceDate)
                        if let held = clock.pausedFor(at: now) {
                            Text(verbatim: RunCopy.paused(WorkoutLogCopy.clock(held)))
                                .font(IronroadStyle.gameFont(size: 34)).foregroundStyle(IronroadStyle.figure)
                                .shadow(color: .black, radius: 0, x: 3, y: 3)
                                .padding(.leading, 22).padding(.top, 66)
                                .accessibilityIdentifier("train.run.paused-for")
                        }
                    }
                }
            }
        }
        .task { if art == nil { art = await JourneyArt.load() } }
    }
}
#endif
