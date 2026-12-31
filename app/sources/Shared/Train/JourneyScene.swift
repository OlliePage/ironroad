import IronroadCore
import SwiftUI

extension EnvironmentValues {
    /// Only medals with a visible finish time in the iPad standings.
    @Entry var listedRoadMedals: Set<Medal> = []
}

extension JourneyKit.Figure {
    /// The drawings of its stride, stroke or turn, side by side.
    var strip: String {
        switch self {
        case .runner: "TrainRunStride"
        case .walker: "TrainWalkStride"
        case .boat: "TrainRowStroke"
        case .bicycle: "TrainRideTurn"
        }
    }

    /// Where its head and shoulders begin, for the tab of one who is out of sight.
    fileprivate var bust: CGPoint {
        switch self {
        case .runner: CGPoint(x: 21, y: 2)
        case .walker: CGPoint(x: 20, y: 1)
        case .boat: CGPoint(x: 54, y: 12)
        case .bicycle: CGPoint(x: 25, y: 0)
        }
    }
}

/// The road's pictures, cut up and unpacked before anything moves.
struct JourneyArt: Sendable {
    fileprivate let kit: JourneyKit, body: OwnBody?
    fileprivate let scope: String?, wardrobe: UUID?
    fileprivate let far: UIImage, ground: UIImage, stone: UIImage
    fileprivate let rook: FigureArt?
    fileprivate let stride: FigureArt
    fileprivate let fallbackStride: FigureArt?
    let fireworks: [UIImage]
    fileprivate let coins: [Medal: UIImage]
    fileprivate let standing: FigureArt?
    fileprivate let fallbackStanding: FigureArt?

    fileprivate static func load(_ kit: JourneyKit, of body: OwnBody?, scope: String?, ready: WardrobeReady?) async -> JourneyArt {
        let paused = kit.figure.isOnFoot ? await ready?.figure("TrainRunPaused", using: .shipped) : nil
        let stride = await ready?.figure(kit.figure.strip, using: .shipped)
        let fullyDressed = stride != nil && (!kit.figure.isOnFoot || paused != nil)
        return await Task.detached(priority: .userInitiated) {
            let standing = kit.figure.isOnFoot
                ? (fullyDressed ? paused : nil) ?? OwnBodyArt.shipped.figure("TrainRunPaused", of: body) : nil
            let strideArt = (fullyDressed ? stride : nil) ?? OwnBodyArt.shipped.figure(kit.figure.strip, of: body)
            return JourneyArt(kit: kit, body: body, scope: scope, wardrobe: ready?.id,
                              far: picture("TrainRunFar"), ground: picture(kit.ground == .river ? "TrainRowRiver" : "TrainRunGround"), stone: picture("TrainRunStone"),
                              rook: OwnBodyArt.shipped.figure(kit.figure.strip, of: nil),
                              stride: strideArt,
                              fallbackStride: scope == nil ? nil : OwnBodyArt.shipped.figure(kit.figure.strip, of: nil),
                              fireworks: strip("TrainRunFireworks", of: JourneyFrame.bursts.drawings),
                              coins: Dictionary(uniqueKeysWithValues: Medal.allCases.map { ($0, picture($0.coin)) }),
                              standing: standing,
                              fallbackStanding: scope != nil && kit.figure.isOnFoot
                                  ? OwnBodyArt.shipped.figure("TrainRunPaused", of: nil) : nil)
        }.value
    }

    static func picture(_ name: String) -> UIImage {
        #if os(watchOS)
        UIImage(named: name) ?? UIImage()
        #else
        UIImage(named: name).flatMap { $0.preparingForDisplay() ?? $0 } ?? UIImage()
        #endif
    }

    static func strip(_ name: String, of count: Int) -> [UIImage] {
        let row = picture(name), width = row.size.width / CGFloat(count)
        return (0..<count).map { cut(row, CGRect(x: CGFloat($0) * width, y: 0, width: width, height: row.size.height)) }
    }

    private static func cut(_ image: UIImage, _ box: CGRect) -> UIImage {
        let pixels = box.applying(CGAffineTransform(scaleX: image.scale, y: image.scale))
        return image.cgImage?.cropping(to: pixels).map { UIImage(cgImage: $0, scale: image.scale, orientation: .up) } ?? UIImage()
    }
}

private struct JourneyArtLoader: ViewModifier {
    @Binding var art: JourneyArt?
    let kit: JourneyKit?
    @Environment(\.ownBody) private var ownBody
    @Environment(\.wardrobeScope) private var scope
    @Environment(\.wardrobeReady) private var ready

    private struct Subject: Equatable {
        let kit: JourneyKit?
        let body: OwnBody?
        let scope: String?
        let ready: UUID?
    }

    func body(content: Content) -> some View {
        let available: WardrobeReady? = kit.flatMap { kit in
            let poses = kit.figure.isOnFoot ? [kit.figure.strip, "TrainRunPaused"] : [kit.figure.strip]
            return ready.flatMap { $0.includesAll(poses) ? $0 : nil }
        }
        let subject = Subject(kit: kit, body: ownBody, scope: scope, ready: available?.id)
        content.task(id: subject) {
            guard let kit = subject.kit, art?.kit != kit || art?.body != subject.body ||
                    art?.scope != subject.scope || art?.wardrobe != subject.ready else { return }
            let drawn = await JourneyArt.load(kit, of: subject.body, scope: subject.scope, ready: available)
            if !Task.isCancelled { art = drawn }
        }
    }
}

extension View {
    /// Unpacks the road for `kit`, and again when the player's body or gear changes. What was there stays up meanwhile.
    func loads(_ art: Binding<JourneyArt?>, for kit: JourneyKit?) -> some View { modifier(JourneyArtLoader(art: art, kit: kit)) }
}

/// One moment of a race: the road going by, you, and whoever runs with you. Any
/// moment can be drawn by itself. Everything is measured up from the bottom,
/// so a taller road shows more sky.
struct JourneyScene: View {
    let instant: RaceInstant
    var kit = JourneyKit.running
    let art: JourneyArt
    /// Your own turns of the pedals, from a machine that counts them.
    var turns: Double?
    /// Too small for a word: the road in the corner of an iPad's map.
    var isBare = false
    /// A wide rowing board reserves the edges for the personal gap and standings.
    var wideRow = false
    /// At the top right, where something else stands: the map in the corner of an iPad. What is written keeps clear of it, and so does everybody.
    var corner = CGSize.zero
    /// The whole of a Watch's screen.
    var fillsWrist = false
    @Environment(\.listedRoadMedals) private var listedRoadMedals
    @Environment(\.displayScale) private var displayScale
    @Environment(\.wardrobeScope) private var scope
    #if os(iOS)
    @State private var companion: JourneyPet?
    #endif

    private var stride: FigureArt? { scope == art.scope ? art.stride : art.fallbackStride }

    static let ghostName = Color(hex: 0xCFE0EE)
    /// As TRAIN's quiet buttons are edged on iPhone. The Watch draws this road too.
    private static let tabEdge = Color(hex: 0x6D5A38)

    var body: some View {
        Canvas { context, size in
            let frame = JourneyFrame(instant, kit: kit, yourCycles: turns, width: size.width, height: size.height, covered: corner.width, fillsWrist: fillsWrist, listedMedals: listedRoadMedals)
            context.clip(to: Path(CGRect(origin: .zero, size: size)))
            let lanes = riverLanes(frame)
            scenery(frame, size, context, lanes: lanes)
            for stone in frame.stones { draw(stone, frame, size, context) }
            for burst in frame.fireworks {
                let side = 120 * frame.scale
                context.draw(pixels(art.fireworks[burst.drawing]),
                             in: whole(CGRect(x: burst.middle - side / 2, y: size.height - 140 * frame.scale, width: side, height: side)))
            }
            let bikes = PhoneBikeLanes(frame, instant: instant, figure: kit.figure)
            if frame.dusk > 0 { context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: 0x182041).opacity(0.6 * frame.dusk))) }
            for runner in frame.ghosts {
                var ghost = context
                // Whoever you run with is pale blue, medal or none.
                let metal = runner.ghost.isMain ? nil : runner.ghost.medal
                ghost.opacity = metal == nil ? 0.55 : 0.74
                ghost.addFilter(.colorMatrix(metal?.tint ?? .ghost))
                // Out of step in this too.
                if let lanes {
                    let rect = lanes.ghost(at: runner.middle, above: runner.top - kit.figure.top.ghost)
                    skiff(stride, pose: runner.pose, rect: rect, ghost)
                    continue
                }
                if runner.ghost.isMain, let middle = bikes?.ghost {
                    draw(runner.pose, middle: middle, top: runner.top + 4, frame, size, ghost)
                } else {
                    draw(runner.pose, middle: runner.middle, top: runner.top, frame, size, ghost)
                }
            }
            for grain in frame.dust {
                let box = CGRect(x: frame.middle + grain.x * frame.scale, y: size.height - (20.5 + grain.y) * frame.scale,
                                 width: grain.size * frame.scale, height: grain.size * frame.scale)
                context.fill(Path(whole(box)), with: .color(Color(hex: 0xD9C79C).opacity(grain.opacity)))
            }
            if lanes == nil, let rival = instant.rival, let name = instant.rivalName,
               kit.figure == .runner || kit.figure == .bicycle {
                let x = min(size.width - 32, max(32, frame.yourMiddle - rival.gap * frame.scale * 3))
                let top = frame.yourTop + 17
                let cycle = rival.metres / kit.metresPerCycle + 0.35
                let pose: JourneyFrame.Pose = rival.isStanding ? .standing : .stride(kit.drawing(cycle))
                var purple = context
                purple.addFilter(.colorMultiply(Color(hex: 0xC598FA)))
                draw(pose, middle: x, top: top, frame, size, purple)
                if !isBare && !frame.isOnWrist {
                    let tag = Text(verbatim: name + "  " + String(Int(abs(rival.gap))) + (rival.gap < 0 ? " m ahead" : " m behind"))
                        .font(IronroadStyle.gameFont(size: 16)).foregroundStyle(Color(hex: 0xE6C7FF))
                    let label = context.resolve(tag)
                    let w = min(size.width - 12, label.measure(in: size).width + 12)
                    let box = CGRect(x: min(size.width - w - 6, max(6, x - w / 2)),
                                     y: max(4, size.height - top * frame.scale - 26), width: w, height: 22)
                    context.fill(Path(roundedRect: box, cornerRadius: 5), with: .color(Color(hex: 0x34233F)))
                    context.draw(label, in: box.insetBy(dx: 5, dy: 1))
                }
            }
            if let lanes, let rival = instant.rival {
                let cycles = rival.metres / kit.metresPerCycle + 0.35
                let pose: JourneyFrame.Pose = rival.isStanding || instant.dusk > 0 ? .standing : .stride(kit.drawing(cycles))
                skiff(art.rook, pose: pose, rect: lanes.rook, isRook: true, context)
                skiff(stride, pose: frame.you, rect: lanes.player, context)
            } else {
                if let rival = instant.rival, kit.figure != .boat {
                    drawRook(rival, frame, size, context, bikes: bikes)
                }
                draw(frame.you, middle: bikes?.player ?? frame.yourMiddle,
                     top: frame.yourTop - (bikes == nil ? 0 : 4), frame, size, context)
            }
            #if os(iOS)
            if let companion, companion.skill == instant.pet, scope == art.scope {
                companion.draw(in: context, frame: frame, kit: kit, instant: instant, boat: lanes?.player)
            }
            #endif
            // The wrist has a badge of its own size (`WatchRunBadge`).
            if !frame.isOnWrist, !isBare { words(frame, size, context, bikes: bikes) }
        } symbols: {
            #if os(iOS)
            if !isBare, let rival = instant.rival, let words = RoadRook.forFigure(kit.figure) {
                let line = words.speech(rival)
                RoadSpeech(gap: RoadRook.gap(rival.gap), line: line)
                    .frame(width: line == nil ? 174 : 284, height: line == nil ? 27 : 58)
                    .tag("road-speech")
            }
            #endif
        }
        .accessibilityIdentifier("train.run.road")
        #if os(iOS)
        .task(id: instant.pet) {
            guard let skill = instant.pet else { companion = nil; return }
            guard companion?.skill != skill else { return }
            let drawn = await Task.detached(priority: .utility) { try? JourneyPet(skill: skill) }.value
            if !Task.isCancelled { companion = drawn }
        }
        #endif
    }

    /// Leave a little daylight between the two silhouettes as the lead changes.
    private func roadMiddle(_ rival: RowRivalInstant, _ frame: JourneyFrame, _ size: CGSize) -> CGFloat {
        let gap = (instant.you - rival.metres) / kit.metresToOne
        let margin = kit.figure.size.width * roadScale(frame) / 2
        let right = max(margin, size.width - corner.width - margin)
        let spread = GhostScale.offset(gap: gap, width: size.width) + margin * tanh(-gap * 1.5)
        return min(right, max(margin, frame.yourMiddle + spread))
    }

    private func roadScale(_ frame: JourneyFrame) -> CGFloat {
        guard kit.figure != .boat, instant.rival != nil else { return frame.scale }
        if frame.fillsWrist { return frame.scale * 0.64 }
        if kit.figure == .bicycle, !frame.isOnWrist, frame.size.width < 700 {
            return PhoneBikeLanes.scale(width: frame.size.width, pixels: frame.scale)
        }
        return frame.scale * (kit.figure == .bicycle ? 0.76 : 0.9)
    }

    private func roadRise(_ frame: JourneyFrame) -> CGFloat {
        if frame.fillsWrist { return 5 }
        return !frame.isOnWrist && frame.size.width < 700 ? 4 : 7
    }

    private func drawRook(_ rival: RowRivalInstant, _ frame: JourneyFrame, _ size: CGSize, _ context: GraphicsContext, bikes: PhoneBikeLanes?) {
        let middle = bikes?.rook ?? roadMiddle(rival, frame, size)
        let turns = rival.metres / kit.metresPerCycle + 0.35
        let pose: JourneyFrame.Pose = rival.isStanding && kit.figure.isOnFoot ? .standing : .stride(kit.drawing(turns))
        var dark = context
        dark.addFilter(.colorMatrix(.rook))
        draw(pose, middle: middle, top: frame.yourTop + roadRise(frame), frame, size, dark, isRook: true)
    }

    /// Keep all three waterlines distinct even as the bows draw level.
    private func riverLanes(_ frame: JourneyFrame) -> RowingLanes? {
        guard kit.figure == .boat, let rival = instant.rival else { return nil }
        return RowingLanes(frame, rival: rival, covered: corner.width, threeLanes: !frame.isOnWrist && !instant.ghosts.isEmpty, wideRow: wideRow)
    }

    private func skiff(_ art: FigureArt?, pose: JourneyFrame.Pose, rect: CGRect, isRook: Bool = false, _ context: GraphicsContext) {
        guard let art else { return }
        let index: Int
        switch pose {
        case .standing: index = 4
        case .stride(let drawing): index = drawing
        }
        var boat = context
        if isRook { boat.addFilter(.colorMatrix(.rook)) }
        boat.draw(art.image(index), in: whole(art.box(rect)))
    }

    // MARK: - The road

    private func scenery(_ frame: JourneyFrame, _ size: CGSize, _ context: GraphicsContext, lanes: RowingLanes?) {
        // A road taller than the hills has sky above them.
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: 0x2B2B45)))
        func row(_ image: UIImage, _ length: Double, _ height: Double, top: Double, gone: Double, scale: Double) {
            let picture = context.resolve(Image(uiImage: image).interpolation(.high))
            var left = -gone * scale + (size.width - length * scale) / 2
            while left > 0 { left -= length * scale }
            while left < size.width {
                context.draw(picture, in: whole(CGRect(x: left, y: size.height - top, width: length * scale, height: height * scale)))
                left += length * scale
            }
        }
        row(art.far, JourneyFrame.hillsLength, 180, top: frame.hillsTop, gone: frame.hills, scale: frame.hillsScale)
        let edge = size.height - frame.hillsTop
        if edge > 0 {
            // The painted sky goes up into the other, with no edge where it ends.
            let blend = CGRect(x: 0, y: edge - 1, width: size.width, height: 70 * frame.hillsScale)
            context.fill(Path(blend), with: .linearGradient(Gradient(colors: [Color(hex: 0x2B2B45), Color(hex: 0x2B2B45).opacity(0)]),
                                                            startPoint: CGPoint(x: 0, y: edge), endPoint: CGPoint(x: 0, y: blend.maxY)))
        }
        // Raise the bank as the third boat comes in so the ghost still sits on water.
        let arrival = kit.figure == .boat ? min(1, max(0, (instant.rival?.joinedFor ?? 0) / 1.5)) : 0
        let riverHeight = 1 + (frame.isOnWrist ? 0 : 0.24 * arrival)
        // The bank ends 57 art pixels above the foot of the river tile. A wide scene
        // needs enough water for the far wake even while Rook is still entering.
        let depth = max(riverHeight, (lanes?.waterDepth ?? 0) / (57 * frame.scale))
        row(art.ground, JourneyFrame.groundLength, kit.ground.height * depth, top: kit.ground.top * depth * frame.scale,
            gone: frame.ground, scale: frame.scale)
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
        context.draw(Image(uiImage: art.stone).interpolation(.high), in: box)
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
    private func draw(_ pose: JourneyFrame.Pose, middle: Double, top: Double, _ frame: JourneyFrame, _ size: CGSize,
                      _ context: GraphicsContext, isRook: Bool = false) {
        let stride = isRook ? art.rook : self.stride
        let scale = roadScale(frame), figure = kit.figure.size
        // Keep the soles and tyres on their original tracks when three share the road.
        let foot = size.height - (top - figure.height) * frame.scale
        let box = whole(CGRect(x: middle - figure.width * scale / 2, y: foot - figure.height * scale, width: figure.width * scale, height: figure.height * scale))
        if kit.figure == .boat {
            skiff(stride, pose: pose, rect: box, context)
            return
        }
        // Keep the shadow on the road through the airborne part of the stride.
        // Tyres meet the road 3⅓ units above the frame edge, soles one (two at rest).
        let riding = kit.figure == .bicycle
        let inset: CGFloat = riding ? 10.0 / 3 : (pose == .standing ? 2 : 1)
        let radius = (riding ? 24 : 14) * scale
        let shadow = CGRect(x: box.midX - radius, y: box.maxY - (inset + 1.45) * scale, width: 2 * radius, height: 2.9 * scale)
        context.fill(Path(ellipseIn: shadow), with: .color(Color(hex: 0x241C17).opacity(0.36)))
        switch pose {
        case .stride(let drawing):
            if let stride { context.draw(stride.image(drawing), in: stride.box(box)) }
        case .standing:
            guard !isRook, let standing = scope == art.scope ? art.standing : art.fallbackStanding else {
                if let stride { context.draw(stride.image(stride.drawings.count - 1), in: stride.box(box)) }
                return
            }
            context.draw(standing.image(0), in: standing.box(box))
        }
    }

    // MARK: - What is said on it

    /// How far up the road the level on a stone reaches, in art pixels.
    private static let levelTop = 92.0
    /// Of `corner`: the switch under the map, what is between them, and the round corner of the map's frame.
    private static let underMap: CGFloat = 76

    /// Where the road ends for something written this far down.
    private func end(_ size: CGSize, at top: CGFloat) -> CGFloat { top < corner.height ? size.width - corner.width : size.width }

    /// How large it is all written.
    private struct Sizes {
        let text: CGFloat
        /// "You are past it", and how far up the middle of it is.
        let front: CGFloat, up: CGFloat
        /// Round a name: in from its side and its top, how much higher it is than its letters, and its corners.
        let inset: CGSize, taller: CGFloat, corner: CGFloat
        /// A name's top over the top of the runner's picture, and a coin's.
        let name: CGFloat, over: CGFloat
        /// Across a coin over a head, and one beside words: whole pixels of the screen to each of its 17.
        let coin: CGFloat, small: CGFloat
        /// A medal's tab: its height, how far up the lowest begins, and each one over it.
        let tab: CGFloat, foot: CGFloat, step: CGFloat
        /// How far up the tab of whoever you run with begins, clear of three medals.
        let away: CGFloat

        static let phone = Sizes(text: 20, front: 34, up: 177, inset: CGSize(width: 8, height: 1), taller: 3, corner: 4, name: 24, over: 20,
                                 coin: 68.0 / 3, small: 68.0 / 3, tab: 34, foot: 42, step: 38, away: 196)
        /// Boards `PadRun` and `MedalPad`.
        static let wide = Sizes(text: 28, front: 52, up: 269, inset: CGSize(width: 12, height: 2), taller: 6, corner: 6, name: 34, over: 34,
                                coin: 34, small: 25.5, tab: 46, foot: 62, step: 52, away: 230)
        /// The width decides, and never the device.
        static func of(_ size: CGSize) -> Sizes { size.width >= 1_100 ? .wide : .phone }
    }

    private func words(_ frame: JourneyFrame, _ size: CGSize, _ context: GraphicsContext, bikes: PhoneBikeLanes?) {
        let sizes = Sizes.of(size), head = kit.figure.head * frame.scale
        let colour = instant.gap.rounded() < 0 ? IronroadStyle.lagging : IronroadStyle.progress
        let front = (instant.inFrontFor ?? instant.behindFor).map(FrontWords.init), isPast = instant.inFrontFor != nil
        var taken: [CGRect] = []
        let lanes = riverLanes(frame)
        // TrainRunViewSwitch has three 46-point buttons in the upper trailing corner.
        func labelEnd(at top: CGFloat) -> CGFloat {
            if instant.rival != nil, !frame.isOnWrist, size.width < 700, top < 112 { return min(size.width - 156, end(size, at: top)) }
            return end(size, at: top)
        }
        var speech: CGRect?
        if let rival = instant.rival, front == nil, instant.dusk == 0,
           let symbol = context.resolveSymbol(id: "road-speech") {
            let phone = size.width < 700
            let speaking = symbol.size.height > 30
            let right = end(size, at: 80) - (phone ? 12 : 24)
            // The wide title ends at 333. The map's leading edge sets the other limit.
            let leading: CGFloat = size.width >= 1_100 && size.height >= 350 ? 349 : 16
            let available = right - (phone ? 98 : leading)
            let factor = min(phone ? (speaking ? 0.95 : 1) : 1.44, max(0.6, available / symbol.size.width))
            let width = symbol.size.width * factor, height = symbol.size.height * factor
            let middle = bikes?.rook ?? roadMiddle(rival, frame, size)
            let left = phone ? right - width : min(right - width, max(leading, middle - width * 0.6))
            // Bound the pointer by the whole drawing, including hair in every stride.
            // On a short road leave it off when there is no daylight below the plate.
            let foot = size.height - (frame.yourTop + roadRise(frame) - kit.figure.size.height) * frame.scale
            let head = foot - kit.figure.size.height * roadScale(frame)
            // On taller roads keep the pointer just above Rook and the quiet badge level with the ghost.
            let top: CGFloat
            if phone {
                let ghostTop = size.height - kit.figure.top.ghost * frame.scale - sizes.name
                top = speaking ? max(108, floor(head) - height - 16) : max(131, ghostTop - 4)
            } else {
                top = min(78, max(24, size.height - 270))
            }
            let box = CGRect(x: left, y: top, width: width, height: height)
            let depth = min(9 * factor, floor(head) - box.maxY - 5)
            if speaking, depth >= 3 {
                let x = min(box.maxX - 16, max(box.minX + 26, middle))
                var tail = Path()
                tail.move(to: CGPoint(x: x - 1.8 * depth, y: box.maxY - 1))
                tail.addLine(to: CGPoint(x: x, y: box.maxY + depth))
                tail.addLine(to: CGPoint(x: x + 2 * factor, y: box.maxY - 1))
                context.fill(tail, with: .color(Color(hex: 0x241923)))
                context.stroke(tail, with: .color(Color(hex: 0xC89D77)), lineWidth: factor)
            }
            context.draw(symbol, in: box)
            taken.append(box)
            speech = box
        }
        if let rival = instant.rival, let lanes, front == nil {
            let joined = rival.joinedFor < RowRivalInstant.momentSeconds
            let distance = RaceWords.distance(abs(rival.gap), .rowing)
            let direction = rival.gap < 0 ? "ahead" : "behind"
            let gap = abs(rival.gap) < 0.5 ? "level" : "\(distance) \(direction)"
            let words = joined ? "\(instant.rivalName ?? RowRivalInstant.name) joined!" : "\(instant.rivalName ?? RowRivalInstant.name)  \(gap)"
            let ink = joined ? IronroadStyle.figure : rival.gap < 0 ? IronroadStyle.lagging : IronroadStyle.progress
            let text = context.resolve(Text(verbatim: words).font(IronroadStyle.gameFont(size: sizes.text)).foregroundStyle(ink))
            let measured = text.measure(in: CGSize(width: size.width - 32, height: 60))
            let width = measured.width + sizes.inset.width * 2
            let top = max(8, lanes.rook.minY - measured.height - 3)
            let left = min(max(8, lanes.rook.midX - width / 2), labelEnd(at: top) - width - 8)
            let box = whole(CGRect(x: left, y: top, width: width, height: measured.height + sizes.taller))
            context.fill(Path(roundedRect: box, cornerRadius: sizes.corner), with: .color(IronroadStyle.background.opacity(0.87)))
            context.draw(text, at: CGPoint(x: box.midX, y: box.midY))
            taken.append(box)
        }
        // Not while "You are past it" is up, for they share the place.
        if let name = instant.name, front == nil, let runner = frame.ghosts.last(where: \.ghost.isMain) {
            let gap = IronroadStyle.numberText(RaceWords.gap(instant.gap), size: sizes.text).foregroundStyle(colour)
            var badge = context.resolve(Text("\(Text(verbatim: name).foregroundStyle(Self.ghostName)) \(gap)").font(IronroadStyle.gameFont(size: sizes.text)))
            let medal = runner.ghost.medal, mark = medal == nil ? 0 : sizes.small + 6
            var room = badge.measure(in: CGSize(width: size.width - 32 - mark, height: 60))
            var top = (lanes?.ghost(at: runner.middle, above: 0).minY ?? (size.height - kit.figure.top.ghost * frame.scale)) - (kit.figure.isOnFoot ? sizes.name : sizes.name - 6)
            var width = room.width + 2 * sizes.inset.width + mark
            var left = min(max((bikes?.ghost ?? runner.middle) + head - width / 2, 8), labelEnd(at: top) - 8 - width)
            if let speech, top < speech.maxY + 4, left + width > speech.minX - 4 {
                // Keep the gap with its ghost even when the reply leaves only a narrow column.
                let available = max(48, speech.minX - 12)
                if width > available {
                    let label = Text(verbatim: name).foregroundStyle(Self.ghostName)
                    let distance = IronroadStyle.numberText(RaceWords.gap(instant.gap), size: 17).foregroundStyle(colour)
                    badge = context.resolve(Text("\(label)\n\(distance)").font(IronroadStyle.gameFont(size: 17)))
                    room = badge.measure(in: CGSize(width: available - mark - 2 * sizes.inset.width, height: 42))
                    width = room.width + 2 * sizes.inset.width + mark
                    top = min(top, speech.maxY - room.height - sizes.taller)
                }
                left = max(8, speech.minX - width - 4)
            }
            let box = whole(CGRect(x: left, y: top, width: width, height: room.height + sizes.taller))
            context.fill(Path(roundedRect: box, cornerRadius: sizes.corner), with: .color(IronroadStyle.background.opacity(0.77)))
            if let medal { draw(medal, sizes.small, at: CGPoint(x: box.minX + sizes.inset.width + sizes.small / 2, y: box.midY), context) }
            context.draw(badge, in: CGRect(x: box.minX + sizes.inset.width + mark, y: box.minY + sizes.inset.height, width: room.width, height: room.height))
            taken.append(box)
        }
        // A medal has no name. Its coin is over its head, and higher where something is there already.
        let over = kit.figure == .boat ? sizes.over - 4 : sizes.over
        for runner in frame.ghosts where !runner.ghost.isMain {
            guard let medal = runner.ghost.medal else { continue }
            let top = (lanes?.ghost(at: runner.middle, above: runner.top - kit.figure.top.ghost).minY ?? (size.height - runner.top * frame.scale)) - over
            let above = CGRect(x: CGFloat(runner.middle + head) - sizes.coin / 2, y: top, width: sizes.coin, height: sizes.coin)
            let place = MedalCoinPlace.clear(above, of: taken)
            taken.append(place)
            draw(medal, sizes.coin, at: CGPoint(x: place.midX, y: place.midY), turned: runner.ghost.passedFor.map(MedalTurn.width) ?? 1, context)
        }
        for edge in frame.edges {
            if edge.ghost.isMain { draw(edge, size, colour, context) } else { draw(medal: edge, size, context) }
        }
        if let front {
            var pop = context
            pop.opacity = front.opacity
            pop.translateBy(x: frame.middle, y: size.height - min(sizes.up, size.height * 0.625) - front.lift)
            pop.scaleBy(x: front.scale, y: front.scale)
            let words = Text(isPast ? RaceWords.inFront : RaceWords.behind).font(IronroadStyle.gameFont(size: sizes.front))
            pop.draw(words.foregroundStyle(.black), at: CGPoint(x: 3, y: 3))
            pop.draw(words.foregroundStyle(isPast ? IronroadStyle.figure : IronroadStyle.lagging), at: .zero)
        }
    }

    private func draw(_ medal: Medal, _ across: CGFloat, at place: CGPoint, turned: Double = 1, _ context: GraphicsContext) {
        guard let coin = art.coins[medal] else { return }
        let side = WholePixelImage.side(within: across, grid: 17, displayScale: displayScale)
        let box = whole(CGRect(x: place.x - side / 2, y: place.y - side / 2, width: side, height: side))
        context.draw(pixels(coin), in: box.insetBy(dx: side * (1 - turned) / 2, dy: 0))
    }

    /// A medal out of sight: a small tab low down, the nearest one lowest.
    private func draw(medal edge: JourneyFrame.Edge, _ size: CGSize, _ context: GraphicsContext) {
        guard let medal = edge.ghost.medal else { return }
        let isBehind = edge.side == .behind, sizes = Sizes.of(size), coin = sizes.small
        let gap = context.resolve(IronroadStyle.numberText(RaceWords.gap(edge.gap), size: sizes.text).font(IronroadStyle.gameFont(size: sizes.text))
            .foregroundStyle(edge.gap < 0 ? IronroadStyle.lagging : IronroadStyle.progress))
        let text = gap.measure(in: CGSize(width: size.width / 2, height: sizes.tab)), width = 39 + coin + text.width, height = sizes.tab
        let top: CGFloat = size.height - sizes.foot - sizes.step * CGFloat(edge.row)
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
        draw(medal, coin, at: CGPoint(x: inward(23 + coin / 2), y: middle), context)
        let start = inward(29 + coin)
        context.draw(gap, in: CGRect(x: isBehind ? start : start - text.width, y: middle - text.height / 2, width: text.width, height: text.height))
    }

    /// Whoever is out of sight, at the side they went off.
    private func draw(_ edge: JourneyFrame.Edge, _ size: CGSize, _ colour: Color, _ context: GraphicsContext) {
        let isBehind = edge.side == .behind
        let name = context.resolve(Text(verbatim: instant.name ?? "").font(IronroadStyle.gameFont(size: 18)).foregroundStyle(Self.ghostName))
        let gap = context.resolve(IronroadStyle.numberText(RaceWords.gap(instant.gap), size: 22).font(IronroadStyle.gameFont(size: 22)).foregroundStyle(colour))
        let room = CGSize(width: size.width / 2, height: 40), first = name.measure(in: room), second = gap.measure(in: room)
        let text = max(first.width, second.width), width = 72 + text, height = 54.0
        // Beside the map it ends where the frame's round corner begins, or it would stick out under it.
        let straight = isBehind || corner.height == 0 ? size.height : corner.height - Self.underMap
        // A stone that has gone by passes behind it, with its level in sight under it. A river's stones are further up, over it.
        let level = kit.ground == .road ? Self.levelTop * JourneyFrame.scale(width: size.width, height: size.height) : 0
        let up = isBehind ? max(Sizes.of(size).away, level + height) : Sizes.of(size).away
        let top: CGFloat = max(8, min(size.height - up, straight - height))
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
        if let stride {
            small.draw(stride.image(0), in: stride.box(CGRect(x: figure.minX - corner.x, y: figure.minY - corner.y, width: picture.width, height: picture.height)))
        }

        let left = isBehind ? figure.maxX + 6 : figure.minX - 6 - text, wordsTop = middle - (first.height + second.height) / 2
        func at(_ part: CGSize) -> CGFloat { isBehind ? left : left + text - part.width }
        context.draw(name, in: CGRect(origin: CGPoint(x: at(first), y: wordsTop), size: first))
        context.draw(gap, in: CGRect(origin: CGPoint(x: at(second), y: wordsTop + first.height), size: second))
    }

    private func pixels(_ image: UIImage) -> Image { Image(uiImage: image).interpolation(image.scale > 1 ? .high : .none) }

    /// On the screen's own pixels, or the art would blur as it moves.
    private func whole(_ box: CGRect) -> CGRect {
        CGRect(x: (box.minX * displayScale).rounded() / displayScale, y: (box.minY * displayScale).rounded() / displayScale,
               width: box.width, height: box.height)
    }
}

extension ColorMatrix {
    /// A silhouette in the stock skiff. Rook never copies the traveller’s outfit.
    static let rook: ColorMatrix = {
        var ink = ColorMatrix()
        (ink.r1, ink.r2, ink.r3) = (0.13, 0, 0.55)
        (ink.g1, ink.g2, ink.g3) = (0, 0.06, 0.45)
        (ink.b1, ink.b2, ink.b3) = (0, 0.15, 0.7)
        return ink
    }()

    /// The pale blue of a ghost that has no medal.
    static let ghost = lit(red: 1.755, green: 1.86, blue: 1.946)
}

#if os(iOS)
/// The first two panels of the existing portrait sheet. Movement stays on the stock stride.
struct RoadSpeech: View {
    let gap: String
    let line: String?
    var finish = false

    var body: some View {
        let rim = Color(hex: 0xC89D77)
        let name = Text(verbatim: RowRivalInstant.name).foregroundStyle(Color(hex: 0xEDC2F5))
        HStack(spacing: 10) {
            if let line {
                GeometryReader { proxy in
                    let k = proxy.size.width / (finish ? 221 : 220)
                    Image("RookAtPractice").resizable()
                        .frame(width: 887 * k, height: 1774 * k)
                        .offset(x: -(finish ? 466 : 451) * k, y: -(finish ? 632 : 46) * k)
                }
                .aspectRatio(1, contentMode: .fit)
                .clipShape(Circle()).overlay(Circle().strokeBorder(rim))
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        name
                        Spacer(minLength: 4)
                        Text(verbatim: gap).font(IronroadStyle.gameFont(size: finish ? 20 : 17)).foregroundStyle(Color(hex: 0xEDCC98))
                    }
                    Text(verbatim: line).foregroundStyle(IronroadStyle.cream)
                }
            } else {
                name
                Text(verbatim: gap).foregroundStyle(IronroadStyle.cream)
            }
        }
        .font(IronroadStyle.gameFont(size: finish ? 23 : 20))
        .lineLimit(1).minimumScaleFactor(0.62)
        .padding(.leading, 7).padding(.trailing, 11).padding(.vertical, line == nil ? 2 : 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: 0x241923), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(rim, lineWidth: 1.3))
    }
}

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
                                     turns: turns?.count(at: now), corner: corner)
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
        .loads($art, for: race.kit)
    }
}
#endif

/// One continuous sunrise for the rest clock on both platforms. Keeping a
/// single landscape avoids decoding nine full-resolution copies on Watch.
struct RestValley: View {
    let road: String
    let light: Double

    var body: some View {
        let daylight = min(1, max(0, light))
        Image(road + "Valley").resizable().interpolation(.high)
            .colorMultiply(RestPortrait.sunlight(daylight))
            .overlay {
                if daylight < 0.5 {
                    ZStack {
                        LinearGradient(colors: [Color(red: 0.045, green: 0.075, blue: 0.16), .clear],
                                       startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.5))
                        Canvas { context, size in
                            // Fixed positions keep stars still when the clock ticks.
                            for index in 1...86 {
                                let x = CGFloat(index * 83 % 173) / 173
                                let y = CGFloat(index * index * 47 % 199) / 199
                                guard x < 0.7 || y < 0.5 else { continue }
                                let diameter = size.height * (index.isMultiple(of: 9) ? 0.003 : 0.0016)
                                let rect = CGRect(x: size.width * x, y: size.height * y * 0.17,
                                                  width: diameter, height: diameter)
                                context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.65)))
                            }
                        }
                    }
                    .opacity(1 - 2 * daylight)
                }
            }
    }
}

enum RiverBoard {
    static let ghostColumn: CGFloat = 0.19
}

/// Presentation only. Positions follow the measured gap and compress near the
/// screen edges. A paused or finished row stays where the two boats stopped.
private struct RowingLanes {
    let player: CGRect
    let rook: CGRect
    let scale: CGFloat
    private let visibleWidth: CGFloat
    let waterDepth: CGFloat
    private let ghostRise: CGFloat
    private let ghostWidth: CGFloat
    private let ghostInset: CGFloat

    init(_ frame: JourneyFrame, rival: RowRivalInstant, covered: CGFloat, threeLanes: Bool, wideRow: Bool) {
        let width = max(1, frame.size.width - covered)
        let height = frame.size.height
        // At a tie all three boats occupy the same horizontal space. Reserve the upper
        // third for controls and labels, and fit each wake above the next rower's head.
        // Keep that scale when the ghost moves off screen so the boats don't jump.
        let water = max(height * 0.45, height - max(136, height * 0.37))
        let wide = threeLanes && wideRow
        let step = min(frame.scale * (frame.fillsWrist ? 0.72 : 1), width / 193, threeLanes ? water / (wide ? 142 : 132) : height / 141)
        let gap = rival.gap
        // A small overtake must read at arm’s length. Keep the measured
        // gap for the label and reserve space for a whole hull on each side.
        visibleWidth = width
        let fullPass = frame.fillsWrist && height > width
        let lead = min(1, abs(gap) / (fullPass ? 2.5 : 3.0))
        let offset = min(width * 0.215, 86 * step) * (gap < 0 ? -lead : lead)
        let middle = width / 2
        let baseline = threeLanes ? 60.0 : (frame.fillsWrist ? 73.0 : 65.0)
        let y = height - baseline * step
        let surge = frame.yourMiddle - frame.middle - (frame.fillsWrist ? 6 : 5.5 * frame.scale)
        scale = step
        player = CGRect(x: middle + offset - 60 * step + surge, y: y, width: 120 * step, height: 64 * step)
        let arriving = max(0, 1 - rival.joinedFor / 1.5)
        // The full-screen Watch pass has no ghost lane. Leave clear water
        // between the closer rower's head and the other boat's wake.
        // The 120 × 64 stroke strip has ink from row 9 to 58. Scale the far hulls
        // in perspective and clear even the high point of a pull.
        let separation = threeLanes ? 42.0 : (fullPass ? 38.0 : 23.0)
        let rivalWidth = (threeLanes ? 100 : 110) * step
        // Leave a strip of open water between the reeds and the far hull.
        waterDepth = threeLanes ? (wide ? 126 : 108) * step : 0
        ghostRise = threeLanes ? 36 : 19
        ghostWidth = (threeLanes ? 82 : 94) * step
        ghostInset = wide ? max(0, width * RiverBoard.ghostColumn - ghostWidth / 2) : 0
        rook = CGRect(x: middle - offset - rivalWidth / 2 - width * arriving * arriving,
                      y: y - separation * step, width: rivalWidth, height: rivalWidth * 64 / 120)
    }

    func ghost(at x: CGFloat, above: CGFloat) -> CGRect {
        let left = min(visibleWidth - ghostWidth - ghostInset, max(ghostInset, x - ghostWidth / 2))
        return CGRect(x: left, y: rook.minY - (ghostRise + above) * scale, width: ghostWidth, height: ghostWidth * 64 / 120)
    }
}

#if os(iOS)
/// Draw the road animal from its actual joints once, off the frame loop. Only
/// the three poses needed by the road are kept, under 600 KiB in all.
private struct JourneyPet: Sendable {
    let skill: Skill
    private let standing: UIImage
    private let aboard: UIImage
    private let steps: [UIImage]

    init?(skill: Skill) throws {
        guard let pet = PetModels.approved[skill],
              let file = Bundle.main.url(forResource: pet.file, withExtension: "glb"),
              let track = VistaLie(position: .zero, before: SIMD3(0, 0, -1), after: SIMD3(0, 0, 1)) else { return nil }
        let body = try TravellerModel(Data(contentsOf: file))
        let rig = try PetRig(body, manner: PetModels.manners[pet.file] ?? PetManner())
        var trot = PetMotion(), rest = PetMotion()
        let still = trot.advance(.init(seconds: 0, place: track), rig: rig)
        let sitting = rest.advance(.init(seconds: 0, place: track, camp: .seated), rig: rig)
        var poses = [still, sitting]
        // Let the stride reach full length before sampling eight frames of one turn.
        for tick in 1...156 {
            let place = track.moved(to: SIMD3(0, 0, Float(tick) * Float(rig.stride / 32)))
            let pose = trot.advance(.init(seconds: rig.stride / 32, place: place), rig: rig)
            if tick >= 128, tick.isMultiple(of: 4) { poses.append(pose) }
        }
        let frames = poses.map { rig.stance($0) }
        guard let images = Self.drawings(body, frames), images.count == 10 else { return nil }
        self.skill = skill
        standing = images[0]
        aboard = images[1]
        steps = Array(images.dropFirst(2))
    }

    private struct Face {
        let a, b, c: SIMD3<Double>
        let colour: SIMD3<Double>
        var depth: Double { a.x + b.x + c.x }
    }

    /// Every pet has its markings painted into the model’s texture. At this
    /// size a triangle covers only part of a pixel. Sample at its centre.
    private static func coat(_ piece: TravellerModel.Piece, _ material: TravellerModel.Material) -> [SIMD3<Double>]? {
        let tint = SIMD3<Double>(material.colour)
        guard let data = material.picture else { return Array(repeating: tint, count: piece.triangles.count / 3) }
        guard let image = UIImage(data: data)?.cgImage, piece.onPicture.count == piece.positions.count,
              let canvas = CGContext(data: nil, width: image.width, height: image.height,
                                     bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
              let rgba = canvas.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        canvas.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let t = piece.triangles
        return withExtendedLifetime(canvas) {
            stride(from: 0, to: t.count, by: 3).map { i in
                let a = piece.onPicture[Int(t[i])], b = piece.onPicture[Int(t[i + 1])], c = piece.onPicture[Int(t[i + 2])]
                let uv = (a + b + c) / Float(3)
                let x = min(image.width - 1, max(0, Int(uv.x * Float(image.width))))
                let y = min(image.height - 1, max(0, Int(uv.y * Float(image.height))))
                let start = (y * image.width + x) * 4
                let rgb = SIMD3<Double>(Double(rgba[start]), Double(rgba[start + 1]), Double(rgba[start + 2]))
                return tint * rgb / 255
            }
        }
    }

    /// A fixed camera and bounds across the strip keep the paws grounded.
    private static func drawings(_ model: TravellerModel, _ frames: [TravellerStance]) -> [UIImage]? {
        var left = Double.infinity, right = -Double.infinity, top = 0.0
        let coats = model.pieces.compactMap { coat($0, model.materials[$0.material]) }
        guard coats.count == model.pieces.count else { return nil }
        var strips: [[Face]] = []
        for frame in frames {
            var faces: [Face] = []
            for (piece, colours) in zip(model.pieces, coats) {
                guard piece.positions.count == piece.joints.count, piece.positions.count == piece.weights.count else { return nil }
                let points = piece.positions.indices.map {
                    frame.carry(piece.positions[$0], joints: piece.joints[$0], weights: piece.weights[$0])
                }
                for p in points {
                    left = min(left, p.z)
                    right = max(right, p.z)
                    top = max(top, p.y)
                }
                let t = piece.triangles
                for i in stride(from: 0, to: t.count - 2, by: 3) {
                    let a = points[Int(t[i])], b = points[Int(t[i + 1])], c = points[Int(t[i + 2])]
                    let normal = (b - a).across(c - a).unit
                    let light = 0.76 + 0.38 * normal.dot(SIMD3(-0.48, 0.77, -0.42))
                    faces.append(Face(a: a, b: b, c: c, colour: colours[i / 3] * light))
                }
            }
            strips.append(faces)
        }
        guard top > 0, right > left else { return nil }
        let scale = min(140 / (right - left), 92 / top)
        func point(_ p: SIMD3<Double>) -> CGPoint {
            CGPoint(x: 72 + (p.z - (left + right) / 2) * scale, y: 2 + p.y * scale)
        }
        return strips.compactMap { strip -> UIImage? in
            guard let canvas = CGContext(data: nil, width: 144, height: 96, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            canvas.setShouldAntialias(false)
            for face in strip.sorted(by: { $0.depth > $1.depth }) {
                let rgb = face.colour
                canvas.setFillColor(red: min(rgb.x, 1), green: min(rgb.y, 1), blue: min(rgb.z, 1), alpha: 1)
                canvas.move(to: point(face.a))
                canvas.addLine(to: point(face.b))
                canvas.addLine(to: point(face.c))
                canvas.fillPath()
            }
            guard let image = canvas.makeImage() else { return nil }
            return UIImage(cgImage: image)
        }
    }

    func draw(in context: GraphicsContext, frame: JourneyFrame, kit: JourneyKit, instant: RaceInstant, boat: CGRect?) {
        let onWater = kit.figure == .boat
        let scale = frame.scale
        let image: UIImage, x: Double, foot: Double, width: Double
        if onWater {
            // Sit at the bow of the player's own skiff, in front of the oars.
            let hull = boat ?? CGRect(x: frame.yourMiddle - 60 * scale, y: frame.size.height - frame.yourTop * scale,
                                      width: 120 * scale, height: 64 * scale)
            x = hull.minX + hull.width * 0.76
            foot = hull.minY + hull.height * 0.57
            width = hull.width * 0.22
            image = aboard
        } else {
            let riding = kit.figure == .bicycle
            width = (skill == .conditioning ? 21 : 35) * scale
            x = max(width / 2, frame.yourMiddle - (riding ? 52 : 35) * scale)
            foot = frame.size.height - 13 * scale
            let cycle = max(0, instant.you) / (riding ? 4 : 1.5)
            let phase = cycle.truncatingRemainder(dividingBy: 1) * Double(steps.count)
            image = instant.isStanding ? standing : steps[min(steps.count - 1, Int(phase))]
            context.fill(Path(ellipseIn: CGRect(x: x - width * 0.35, y: foot - scale, width: width * 0.70, height: scale * 2)),
                         with: .color(Color(hex: 0x241C17).opacity(0.36)))
        }
        let height = width * 2 / 3
        context.draw(Image(uiImage: image).interpolation(.high), in: CGRect(x: x - width / 2, y: foot - height, width: width, height: height))
    }
}
#endif
