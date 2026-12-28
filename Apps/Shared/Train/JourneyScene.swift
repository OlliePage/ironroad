import IronroadCore
import SwiftUI

extension JourneyKit.Figure {
    /// The drawings of its stride, stroke or turn, side by side.
    var strip: String {
        switch self {
        case .runner: "TrainRunStride"
        case .boat: "TrainRowStroke"
        case .bicycle: "TrainRideTurn"
        }
    }

    /// Where its head and shoulders begin, for the tab of one who is out of sight.
    fileprivate var bust: CGPoint {
        switch self {
        case .runner: CGPoint(x: 21, y: 2)
        case .boat: CGPoint(x: 54, y: 12)
        case .bicycle: CGPoint(x: 25, y: 0)
        }
    }
}

/// The road's pictures, cut up and unpacked before anything moves.
struct JourneyArt: Sendable {
    fileprivate let far: UIImage, ground: UIImage, stone: UIImage
    fileprivate let stride: [UIImage], fireworks: [UIImage]
    fileprivate let coins: [Medal: UIImage]
    /// Somebody standing, above and below the waist. A boat at rest is the last of its strokes, and a bicycle whichever turn it stopped at.
    fileprivate let standing: (body: UIImage, legs: UIImage)?

    /// Art pixels from the top of the figure to the waist.
    fileprivate static let waist = 27.0

    static func load(_ kit: JourneyKit = .running) async -> JourneyArt {
        await Task.detached(priority: .userInitiated) {
            let paused = kit.figure == .runner ? picture("TrainRunPaused") : nil
            return JourneyArt(far: picture("TrainRunFar"), ground: picture(kit.ground == .river ? "TrainRowRiver" : "TrainRunGround"), stone: picture("TrainRunStone"),
                              stride: strip(kit.figure.strip, of: kit.drawings),
                              fireworks: strip("TrainRunFireworks", of: JourneyFrame.bursts.drawings),
                              coins: Dictionary(uniqueKeysWithValues: Medal.allCases.map { ($0, picture($0.coin)) }),
                              standing: paused.map {
                                  (cut($0, CGRect(x: 0, y: 0, width: 72, height: waist)), cut($0, CGRect(x: 0, y: waist, width: 72, height: 56 - waist)))
                              })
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
    /// Your own turns of the pedals, from a machine that counts them.
    var turns: Double?
    /// Too small for a word: the road in the corner of an iPad's map.
    var isBare = false
    /// At the top right, where something else stands: the map in the corner of an iPad. What is written keeps clear of it.
    var corner = CGSize.zero
    @Environment(\.displayScale) private var displayScale

    static let ghostName = Color(hex: 0xCFE0EE)
    /// As TRAIN's quiet buttons are edged on iPhone. The Watch draws this road too.
    private static let tabEdge = Color(hex: 0x6D5A38)

    var body: some View {
        Canvas { context, size in
            let frame = JourneyFrame(instant, kit: kit, yourCycles: turns, width: size.width, height: size.height)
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
                // Whoever you run with is pale blue, medal or none.
                let metal = runner.ghost.isMain ? nil : runner.ghost.medal
                ghost.opacity = metal == nil ? 0.55 : 0.74
                ghost.addFilter(.colorMatrix(metal?.tint ?? .ghost))
                // Out of step in this too.
                draw(runner.pose, middle: runner.middle, top: runner.top, breath: second + 1.1, frame, size, ghost)
            }
            for grain in frame.dust {
                let box = CGRect(x: frame.middle + grain.x * frame.scale, y: size.height - (20.5 + grain.y) * frame.scale,
                                 width: grain.size * frame.scale, height: grain.size * frame.scale)
                context.fill(Path(whole(box)), with: .color(Color(hex: 0xD9C79C).opacity(grain.opacity)))
            }
            draw(frame.you, middle: frame.yourMiddle, top: frame.yourTop, breath: second, frame, size, context)
            // The wrist has a badge of its own size (`WatchRunBadge`).
            if !frame.isOnWrist, !isBare { words(frame, size, context) }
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
        row(art.ground, JourneyFrame.groundLength, kit.ground.height, top: kit.ground.top * frame.scale, gone: frame.ground, scale: frame.scale)
        let shade = CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.35)
        context.fill(Path(shade), with: .linearGradient(
            Gradient(colors: [IronroadStyle.background.opacity(0.8), IronroadStyle.background.opacity(0)]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: shade.maxY)))
    }

    private func draw(_ stone: JourneyFrame.Stone, _ frame: JourneyFrame, _ size: CGSize, _ context: GraphicsContext) {
        // The far bank of the wrist's river is just under the clock, so the stone there is smaller, with its level alone on it.
        let isSmall = frame.isOnWrist && kit.ground == .river
        let pixel = isSmall ? 0.65 : frame.scale, width = 60 * pixel, height = 84 * pixel
        // Its foot is at the ghost's feet, and its top clear of the switch. On the wrist it is in the grass, and beside a river on the far bank.
        let foot = (frame.isOnWrist || kit.ground == .river ? kit.ground.stoneFoot : 21.5) * frame.scale
        let box = whole(CGRect(x: stone.middle - width / 2, y: size.height - foot - height, width: width, height: height))
        context.draw(pixels(art.stone), in: box)
        let level = Text(verbatim: "\(stone.level)").font(IronroadStyle.gameFont(size: isSmall ? 16 : 21 * pixel))
        let place = CGPoint(x: box.midX, y: box.minY + (isSmall ? 16.5 : 23 * pixel)), shadow: CGFloat = isSmall ? 1 : 2
        context.draw(level.foregroundStyle(.black), at: CGPoint(x: place.x + shadow, y: place.y + shadow))
        context.draw(level.foregroundStyle(IronroadStyle.figure), at: place)
        guard !isSmall else { return }
        let side = 18 * pixel * stone.skill.iconScale
        context.draw(Image(stone.skill.assetName).interpolation(.none),
                     in: CGRect(x: box.midX - side / 2, y: box.minY + 42 * pixel - side / 2, width: side, height: side))
    }

    /// `top` is art pixels up from the bottom of the road.
    private func draw(_ pose: JourneyFrame.Pose, middle: Double, top: Double, breath: Double, _ frame: JourneyFrame, _ size: CGSize,
                      _ context: GraphicsContext) {
        let scale = frame.scale, figure = kit.figure.size
        let box = whole(CGRect(x: middle - figure.width * scale / 2, y: size.height - top * scale, width: figure.width * scale, height: figure.height * scale))
        switch pose {
        case .stride(let drawing): context.draw(pixels(art.stride[drawing]), in: box)
        case .standing:
            guard let standing = art.standing else { return context.draw(pixels(art.stride[art.stride.count - 1]), in: box) }
            // Breathing: the shoulders settle by one pixel and rise again.
            let settles = breath.truncatingRemainder(dividingBy: 2.6) > 1.4 ? scale : 0, waist = JourneyArt.waist * scale
            context.draw(pixels(standing.legs), in: CGRect(x: box.minX, y: box.minY + waist, width: box.width, height: box.height - waist))
            context.draw(pixels(standing.body), in: CGRect(x: box.minX, y: box.minY + settles, width: box.width, height: waist))
        }
    }

    // MARK: - What is said on it

    /// Where the road ends for something written this far down.
    private func end(_ size: CGSize, at top: CGFloat) -> CGFloat { top < corner.height ? size.width - corner.width : size.width }

    private func words(_ frame: JourneyFrame, _ size: CGSize, _ context: GraphicsContext) {
        let colour = instant.gap.rounded() < 0 ? IronroadStyle.lagging : IronroadStyle.progress
        let front = instant.inFrontFor.map(FrontWords.init)
        var taken: [CGRect] = []
        // The width decides, and never the device: larger words across a wide iPad (board `PadRun`).
        let isWide = size.width >= 1_100, text: CGFloat = isWide ? 28 : 20
        // Not while "You're in front" is up, for they share the place.
        if let name = instant.name, front == nil, let runner = frame.ghosts.last(where: \.ghost.isMain) {
            let gap = IronroadStyle.numberText(RaceWords.gap(instant.gap), size: text).foregroundStyle(colour)
            let badge = context.resolve(Text("\(Text(verbatim: name).foregroundStyle(Self.ghostName)) \(gap)").font(IronroadStyle.gameFont(size: text)))
            let medal = runner.ghost.medal, mark = medal == nil ? 0 : Self.coin + 6
            let room = badge.measure(in: CGSize(width: size.width - 32 - mark, height: 60))
            let top: CGFloat = size.height - CGFloat(kit.figure.top.ghost * frame.scale) - (kit.figure == .runner ? 24 : 18), width = room.width + 16 + mark
            let left = min(max(runner.middle - width / 2, 8), end(size, at: top) - 8 - width)
            let box = whole(CGRect(x: left, y: top, width: width, height: room.height + 3))
            context.fill(Path(roundedRect: box, cornerRadius: 4), with: .color(IronroadStyle.background.opacity(0.77)))
            if let medal { draw(medal, at: CGPoint(x: box.minX + 8 + Self.coin / 2, y: box.midY), context) }
            context.draw(badge, in: CGRect(x: box.minX + 8 + mark, y: box.minY + 1, width: room.width, height: room.height))
            taken.append(box)
        }
        // A medal has no name. Its coin is over its head, and higher where something is there already.
        for runner in frame.ghosts where !runner.ghost.isMain {
            guard let medal = runner.ghost.medal else { continue }
            var place = CGRect(x: runner.middle - Self.coin / 2, y: size.height - runner.top * frame.scale - 20, width: Self.coin, height: Self.coin)
            while let other = taken.first(where: { $0.intersects(place) }) { place.origin.y = other.minY - Self.coin - 2 }
            taken.append(place)
            draw(medal, at: CGPoint(x: place.midX, y: place.midY), turned: runner.ghost.passedFor.map(MedalTurn.width) ?? 1, context)
        }
        for edge in frame.edges {
            if edge.ghost.isMain { draw(edge, size, colour, context) } else { draw(medal: edge, size, context) }
        }
        if let front {
            var pop = context
            pop.opacity = front.opacity
            pop.translateBy(x: size.width / 2, y: (isWide ? size.height * 0.375 : size.height - 177) - front.lift)
            pop.scaleBy(x: front.scale, y: front.scale)
            let words = Text(RaceWords.inFront).font(IronroadStyle.gameFont(size: isWide ? 52 : 34))
            pop.draw(words.foregroundStyle(.black), at: CGPoint(x: 3, y: 3))
            pop.draw(words.foregroundStyle(IronroadStyle.figure), at: .zero)
        }
    }

    /// The width of a medal's coin, 17 pixels of art.
    private static let coin = 68.0 / 3

    private func draw(_ medal: Medal, at place: CGPoint, turned: Double = 1, _ context: GraphicsContext) {
        guard let coin = art.coins[medal] else { return }
        let side = WholePixelImage.side(within: Self.coin, grid: 17, displayScale: displayScale)
        let box = whole(CGRect(x: place.x - side / 2, y: place.y - side / 2, width: side, height: side))
        context.draw(pixels(coin), in: box.insetBy(dx: side * (1 - turned) / 2, dy: 0))
    }

    /// A medal out of sight: a small tab low down, the nearest one lowest.
    private func draw(medal edge: JourneyFrame.Edge, _ size: CGSize, _ context: GraphicsContext) {
        guard let medal = edge.ghost.medal else { return }
        let isBehind = edge.side == .behind
        let gap = context.resolve(IronroadStyle.numberText(RaceWords.gap(edge.gap), size: 20).font(IronroadStyle.gameFont(size: 20))
            .foregroundStyle(edge.gap < 0 ? IronroadStyle.lagging : IronroadStyle.progress))
        let text = gap.measure(in: CGSize(width: size.width / 2, height: 34)), width = 39 + Self.coin + text.width, height = 34.0
        let top: CGFloat = size.height - 42 - CGFloat(38 * edge.row)
        let box = whole(CGRect(x: isBehind ? 0 : end(size, at: top) - width, y: top, width: width, height: height))
        let shape = UnevenRoundedRectangle(topLeadingRadius: isBehind ? 0 : 14, bottomLeadingRadius: isBehind ? 0 : 14,
                                           bottomTrailingRadius: isBehind ? 14 : 0, topTrailingRadius: isBehind ? 14 : 0)
        let outline = shape.path(in: CGRect(x: isBehind ? -4 : box.minX + 0.5, y: box.minY, width: width + 3.5, height: height))
        context.fill(outline, with: .color(Color(hex: 0x10161B).opacity(0.9)))
        context.stroke(outline, with: .color(Self.tabEdge), lineWidth: 1)
        /// Points in from the edge of the screen.
        func inward(_ far: Double) -> CGFloat { isBehind ? box.minX + far : box.maxX - far }
        let middle = box.midY, back = inward(16)
        context.stroke(Path { $0.addLines([CGPoint(x: back, y: middle - 6), CGPoint(x: inward(10), y: middle), CGPoint(x: back, y: middle + 6)]) },
                       with: .color(IronroadStyle.muted), lineWidth: 2.5)
        draw(medal, at: CGPoint(x: inward(23 + Self.coin / 2), y: middle), context)
        let start = inward(29 + Self.coin)
        context.draw(gap, in: CGRect(x: isBehind ? start : start - text.width, y: middle - text.height / 2, width: text.width, height: text.height))
    }

    /// Whoever is out of sight, at the side they went off.
    private func draw(_ edge: JourneyFrame.Edge, _ size: CGSize, _ colour: Color, _ context: GraphicsContext) {
        let isBehind = edge.side == .behind
        let name = context.resolve(Text(verbatim: instant.name ?? "").font(IronroadStyle.gameFont(size: 18)).foregroundStyle(Self.ghostName))
        let gap = context.resolve(IronroadStyle.numberText(RaceWords.gap(instant.gap), size: 22).font(IronroadStyle.gameFont(size: 22)).foregroundStyle(colour))
        let room = CGSize(width: size.width / 2, height: 40), first = name.measure(in: room), second = gap.measure(in: room)
        let text = max(first.width, second.width), width = 72 + text, height = 54.0
        let top: CGFloat = size.height - 196
        let box = whole(CGRect(x: isBehind ? 0 : end(size, at: top) - width, y: top, width: width, height: height))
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
        small.addFilter(.colorMatrix(.ghost))
        // The head and the shoulders.
        let picture = kit.figure.size, corner = kit.figure.bust
        small.draw(pixels(art.stride[0]), in: CGRect(x: figure.minX - corner.x, y: figure.minY - corner.y, width: picture.width, height: picture.height))

        let left = isBehind ? figure.maxX + 6 : figure.minX - 6 - text, wordsTop = middle - (first.height + second.height) / 2
        func at(_ part: CGSize) -> CGFloat { isBehind ? left : left + text - part.width }
        context.draw(name, in: CGRect(origin: CGPoint(x: at(first), y: wordsTop), size: first))
        context.draw(gap, in: CGRect(origin: CGPoint(x: at(second), y: wordsTop + first.height), size: second))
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
    var turns: TurnCount?
    /// Across a wide iPad, with larger words.
    var isWide = false
    /// Of it, where the map stands (`JourneyScene`).
    var corner = CGSize.zero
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
                                     second: now.timeIntervalSinceReferenceDate, turns: turns?.count(at: now), corner: corner)
                        if let held = clock.pausedFor(at: now) {
                            Text(verbatim: RunCopy.paused(WorkoutLogCopy.clock(held)))
                                .font(IronroadStyle.gameFont(size: isWide ? 56 : 34)).foregroundStyle(IronroadStyle.figure)
                                .shadow(color: .black, radius: 0, x: 3, y: 3)
                                .padding(.leading, isWide ? 76 : 22).padding(.top, isWide ? 40 : 66)
                                .accessibilityIdentifier("train.run.paused-for")
                        }
                    }
                }
            }
        }
        .task { if art == nil { art = await JourneyArt.load(race.kit) } }
    }
}
#endif
