import IronroadCore
import SwiftUI

/// The climb up the steps when a medal is won, laid over the top of the finish
/// with the rest of the page dimmed. It plays once, a tap goes to its end, and
/// it leaves the medal and its words at the foot of the map.
struct MedalClimbView: View {
    let climb: MedalClimb
    let kind: MedalKind
    /// The finish's picture on the screen (`.global`). Nil is the top of an iPhone.
    let picture: CGRect?
    /// The foot of the run's figures under the picture. The climb goes far enough down to hide them whole.
    let figuresFoot: CGFloat
    let ended: () -> Void

    @State private var art: (subject: Subject, pictures: MedalClimbArt)?
    @Environment(\.ownBody) private var ownBody
    @Environment(\.wardrobeScope) private var scope

    private struct Subject: Equatable {
        let scope: String?
        let body: OwnBody?
    }
    @State private var started: Date?
    @State private var isOver: Bool
    @Environment(\.workoutMoment) private var moment
    @Environment(\.celebrationFeedback) private var feedback
    @Environment(\.displayScale) private var displayScale

    /// `isOver`: it has been played, and only what it left is shown.
    init(climb: MedalClimb, kind: MedalKind, picture: CGRect? = nil, figuresFoot: CGFloat = 0, isOver: Bool = false, ended: @escaping () -> Void = {}) {
        self.climb = climb
        self.kind = kind
        self.picture = picture
        self.figuresFoot = figuresFoot
        self.ended = ended
        _isOver = State(initialValue: isOver)
    }

    var body: some View {
        let subject = Subject(scope: scope, body: ownBody)
        GeometryReader { proxy in
            let page = proxy.frame(in: .global)
            let place = MedalClimbPlace(picture: picture?.offsetBy(dx: -page.minX, dy: -page.minY)
                ?? CGRect(x: 0, y: 0, width: page.width, height: 318), figuresFoot: figuresFoot - page.minY, displayScale: displayScale)
            WardrobeFigures(poses: MedalClimbArt.poses) { dressed in
                TimelineView(.animation(paused: isOver || moment != nil)) { timeline in
                    if let art, art.subject.scope == subject.scope {
                        let frame = climb.frame(at: isOver ? climb.seconds : moment ?? started.map(timeline.date.timeIntervalSince) ?? 0)
                        ZStack(alignment: .topLeading) {
                            let pictures = art.subject.body == subject.body ? art.pictures.wearing(dressed) : art.pictures
                            MedalClimbScene(frame: frame, art: pictures, medal: climb.win.medal, kind: kind, place: place)
                            if let prize = frame.prize { words(frame, prize, place) }
                        }
                    }
                }
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture(perform: finish)
        .allowsHitTesting(!isOver)
        .task(id: subject) {
            let pictures = await MedalClimbArt.load(subject.body)
            if !Task.isCancelled { art = (subject, pictures) }
        }
        .task(id: art != nil) {
            if art != nil { await play() }
        }
        .accessibilityIdentifier("train.medal.climb")
    }

    private func finish() {
        guard !isOver else { return }
        isOver = true
        ended()
    }

    private func play() async {
        // Its clock starts once there is something to see, or the run in would be missed.
        guard moment == nil, !isOver, !Task.isCancelled else { return }
        // Left part way through and come back to: it never begins again.
        guard started == nil else { return finish() }
        started = .now
        for (second, cue) in climb.cues {
            guard await reaches(second) else { return }
            feedback.celebrate(cue == .step ? .small : .medium)
        }
        if await reaches(climb.seconds) { finish() }
    }

    /// False when the player tapped, or left, before it came.
    private func reaches(_ second: Double) async -> Bool {
        try? await Task.sleep(for: .seconds(max(0, second - Date.now.timeIntervalSince(started ?? .now))), tolerance: .zero)
        return !Task.isCancelled && !isOver
    }

    private func words(_ frame: MedalClimb.Frame, _ prize: MedalClimb.Frame.Prize, _ place: MedalClimbPlace) -> some View {
        let settled = frame.settled, scale = place.scale, corner = place.onPage(place.corner(of: prize, settled: settled)), title = MedalWords.title(climb.win, kind: kind)
        // "Bronze, Half marathon" is too long for the full size beside the medal.
        let large = title.count > 16 ? 34.0 : 40
        return VStack(alignment: .leading, spacing: 0) {
            line(title, size: (large - (large - 28) * settled) * scale, height: (40 - 12 * settled) * scale)
                .foregroundStyle(IronroadStyle.figure)
            line(settled > 0.5 ? MedalWords.rank(climb.win) : MedalWords.story(climb.win, kind: kind),
                 size: (22 - 2 * settled) * scale, height: (24 - 2 * settled) * scale)
                .foregroundStyle(IronroadStyle.cream)
        }
        .opacity(frame.words)
        .offset(x: corner.x + (prize.width + 12) * scale, y: corner.y + (prize.height - (62 - 12 * settled)) / 2 * scale)
    }

    /// The sky behind it moves from dark to bright, so it has an edge all round.
    private func line(_ words: String, size: CGFloat, height: CGFloat) -> some View {
        IronroadStyle.wordsText(words, size: size)
            .font(IronroadStyle.gameFont(size: size))
            .shadow(color: .black, radius: 0, x: -1, y: 0)
            .shadow(color: .black, radius: 0, x: 0, y: -1)
            .shadow(color: .black, radius: 0, x: 2, y: 2)
            .fixedSize()
            .frame(height: height)
    }
}

/// Where the climb is in the finish's picture. It keeps a whole number of the
/// screen's pixels to each of its own. On an iPad's wide page it is all inside
/// the picture, with more sky and hills round it. Anywhere else the picture is
/// shorter than the climb, so its steps go on below, over what the run was.
struct MedalClimbPlace: Equatable {
    /// This much of its sky may go: nothing happens there.
    private static let spare: CGFloat = 32
    /// Where the foot of an iPhone's picture is, in the climb's own points. The medal comes to rest above it.
    private static let foot: CGFloat = 318

    let picture: CGRect
    let scale: CGFloat
    /// From the picture's own edges to the climb's, in its own points. `top` is less than nothing where some of its sky is gone.
    let left, top: CGFloat
    /// Everything the scene fills, in its own points.
    let all: CGRect
    /// How much lower than on an iPhone the picture's foot is.
    let drop: CGFloat
    /// The screen's pixels in one of its points.
    private let pixels: CGFloat

    init(picture: CGRect, figuresFoot: CGFloat, displayScale: CGFloat) {
        self.picture = picture
        let isInside = picture.height >= MedalClimb.height - Self.spare
        let room = isInside ? min(picture.width / MedalClimb.width, picture.height / (MedalClimb.height - Self.spare)) : 1
        pixels = max(1, (room * displayScale + 0.01).rounded(.down))
        scale = pixels / displayScale
        let height = picture.height / scale
        left = (max(0, picture.width / scale - MedalClimb.width) / 2 * pixels).rounded(.down) / pixels
        top = ((isInside ? height - MedalClimb.height : max(0, height - Self.foot)) * pixels).rounded(.down) / pixels
        drop = height - top - Self.foot
        let foot = isInside ? height : max(top + MedalClimb.height, (figuresFoot - picture.minY) / scale)
        all = CGRect(x: -left, y: -top, width: picture.width / scale, height: foot)
    }

    func onPage(_ point: CGPoint) -> CGPoint {
        CGPoint(x: picture.minX + (left + point.x) * scale, y: picture.minY + (top + point.y) * scale)
    }

    func whole(_ value: CGFloat) -> CGFloat { (value * pixels).rounded() / pixels }

    /// The corner that the medal and its words end in, with a little air over them, in a picture of this size.
    static func rest(in picture: CGSize, displayScale: CGFloat) -> CGRect {
        let scale = MedalClimbPlace(picture: CGRect(origin: .zero, size: picture), figuresFoot: 0, displayScale: displayScale).scale
        // "Bronze, Half marathon" is the longest: 200.
        let width = (CGFloat(MedalClimb.foot.x) + 46 + 12 + 200) * scale, height = (foot - CGFloat(MedalClimb.foot.y) + 8) * scale
        return CGRect(x: 0, y: picture.height - height, width: width, height: height)
    }

    /// It ends in the picture's own corner.
    func corner(of prize: MedalClimb.Frame.Prize, settled: CGFloat) -> CGPoint {
        CGPoint(x: whole(prize.corner.x - left * settled), y: whole(prize.corner.y + drop * settled))
    }

    /// The run in begins off the picture's own edge.
    func feet(_ you: MedalClimb.Point) -> MedalClimb.Point {
        MedalClimb.Point(x: you.x - left * max(0, (34 - you.x) / 104), y: you.y)
    }
}

/// The climb's pictures, unpacked before it starts.
private struct MedalClimbArt: Sendable {
    private let pictures: [String: UIImage]
    let standing: FigureArt, stride: FigureArt

    static let poses = ["TrainRunPaused", "TrainRunStride"]

    func wearing(_ dressed: [String: FigureArt]) -> MedalClimbArt {
        MedalClimbArt(pictures: pictures, standing: dressed["TrainRunPaused"] ?? standing, stride: dressed["TrainRunStride"] ?? stride)
    }

    static func load(_ body: OwnBody?) async -> MedalClimbArt {
        let names = ["TrainRunFar", "TrainRunGround", "TrainRunFireworks", "TrainMedalSteps"]
            + Medal.allCases.flatMap { [$0.picture, $0.coin] }
        var pictures: [String: UIImage] = [:]
        for name in names { pictures[name] = await UIImage(named: name)?.byPreparingForDisplay() }
        return MedalClimbArt(pictures: pictures, standing: OwnBodyArt.shipped.figure("TrainRunPaused", of: body),
                             stride: OwnBodyArt.shipped.figure("TrainRunStride", of: body))
    }

    subscript(name: String) -> Image { Image(uiImage: pictures[name] ?? UIImage()).interpolation(.none) }
}

/// One moment of the climb, all but its words.
private struct MedalClimbScene: View {
    let frame: MedalClimb.Frame
    let art: MedalClimbArt
    let medal: Medal
    let kind: MedalKind
    let place: MedalClimbPlace

    @Environment(\.displayScale) private var displayScale
    private static let dark = Color(hex: 0x141109)

    var body: some View {
        let all = place.all
        Canvas { context, size in
            // The rest of the page, on every side of the scene.
            var rest = Path(CGRect(origin: .zero, size: size))
            rest.addRect(CGRect(origin: place.onPage(all.origin), size: CGSize(width: place.picture.width, height: all.height * place.scale)))
            context.fill(rest, with: .color(Self.dark.opacity(frame.shade)), style: FillStyle(eoFill: true))
            let corner = place.onPage(.zero)
            context.translateBy(x: corner.x, y: corner.y)
            context.scaleBy(x: place.scale, y: place.scale)
            if frame.scene > 0 {
                var picture = context
                picture.clip(to: Path(all))
                picture.opacity = frame.scene
                picture.drawLayer(content: scene)
            }
            if frame.settled > 0 {
                let top = 204 + place.drop
                context.fill(Path(CGRect(x: all.minX, y: top, width: all.width, height: 116)), with: .linearGradient(
                    Gradient(colors: [Self.dark.opacity(0), Self.dark.opacity(frame.settled)]),
                    startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: top + 95)))
                // The map ends there and the steps go on below it, so what is left of them darkens too.
                let grass = CGRect(x: all.minX, y: top + 116, width: all.width, height: max(0, all.maxY - top - 116))
                context.fill(Path(grass), with: .color(Self.dark.opacity(frame.settled * frame.scene)))
            }
            for spark in frame.sparks {
                let box = CGRect(x: spark.centre.x, y: spark.centre.y, width: spark.size, height: spark.size)
                let colour = switch spark.colour {
                case .metal: medal.colour
                case .white: Color.white
                case .dust: Color(hex: 0xD9C79C)
                }
                context.fill(Path(box), with: .color(colour.opacity(spark.opacity)))
            }
            if let prize = frame.prize {
                let corner = place.corner(of: prize, settled: frame.settled)
                var spinning = context
                spinning.translateBy(x: corner.x + prize.width / 2, y: corner.y)
                // Both its faces have the number, so it is never seen backwards.
                spinning.scaleBy(x: max(abs(prize.turn), 0.05), y: 1)
                spinning.draw(art[medal.picture], in: CGRect(x: -prize.width / 2, y: 0, width: prize.width, height: prize.height))
            }
        }
    }

    private func scene(_ context: inout GraphicsContext) {
        let all = place.all
        context.fill(Path(all), with: .color(Self.dark))
        row(context, "TrainRunFar", of: 1_072, from: -653, top: -8, height: 360, isTurned: true)
        if all.minY < -8 {
            // More sky over a taller picture: the same clouds, turned over so that they join.
            var over = context
            over.translateBy(x: 0, y: -8)
            over.scaleBy(x: 1, y: -1)
            row(over, "TrainRunFar", of: 1_072, from: -653, top: 0, height: 360, isTurned: true)
        }
        if frame.rays > 0 { rays(context) }
        shadows(context)
        for firework in frame.fireworks {
            cut(context, "TrainRunFireworks", of: 34, showing: firework.drawing,
                in: CGRect(x: place.whole(firework.corner.x), y: place.whole(firework.corner.y), width: 240, height: 240))
        }
        row(context, "TrainRunGround", of: 536, from: -40, top: 322, height: 132)
        context.draw(art["TrainMedalSteps"], in: CGRect(x: 84, y: 244, width: 320, height: 112))
        for (step, box) in zip(frame.steps, Self.blocks) { draw(step, box, context) }
        let glow = CGPoint(x: frame.glowCentre.x, y: frame.glowCentre.y)
        context.fill(Path(CGRect(x: glow.x - 120, y: glow.y - 120, width: 240, height: 240)), with: .radialGradient(
            Gradient(colors: [medal.colour.opacity(0.8 * frame.glow), medal.colour.opacity(0)]), center: glow, startRadius: 0, endRadius: 115))
        for ghost in frame.ghosts {
            var tinted = context
            tinted.opacity = ghost.opacity
            tinted.addFilter(.colorMatrix(ghost.medal.tint))
            tinted.draw(art.standing.image(0), in: art.standing.box(figure(ghost.feet)))
        }
        let you = figure(place.feet(frame.you))
        if let stride = frame.stride {
            context.draw(art.stride.image(stride), in: art.stride.box(you))
        } else {
            context.draw(art.standing.image(0), in: art.standing.box(you))
        }
    }

    /// One picture beside another, as far as the scene goes on either side. Turned, the hills have their sun at the right, behind the highest step.
    private func row(_ context: GraphicsContext, _ name: String, of width: CGFloat, from start: CGFloat, top: CGFloat, height: CGFloat, isTurned: Bool = false) {
        var left = start
        while left > place.all.minX { left -= width }
        while left < place.all.maxX {
            var beside = context
            beside.translateBy(x: isTurned ? left + width : left, y: 0)
            beside.scaleBy(x: isTurned ? -1 : 1, y: 1)
            beside.draw(art[name].interpolation(.high), in: CGRect(x: 0, y: top, width: width, height: height))
            left += width
        }
    }

    /// Where the three stand in the picture of the steps, from bronze up.
    private static let blocks = [CGRect(x: 84, y: 316, width: 100, height: 40), CGRect(x: 184, y: 280, width: 100, height: 76),
                                 CGRect(x: 284, y: 244, width: 118, height: 112)]

    private func figure(_ feet: MedalClimb.Point) -> CGRect {
        CGRect(x: place.whole(feet.x - 72), y: place.whole(feet.y - 110), width: 144, height: 112)
    }

    /// One drawing out of a row of them.
    private func cut(_ context: GraphicsContext, _ name: String, of count: Int, showing index: Int, in box: CGRect) {
        var cut = context
        cut.clip(to: Path(box))
        cut.draw(art[name], in: CGRect(x: box.minX - box.width * CGFloat(index), y: box.minY, width: box.width * CGFloat(count), height: box.height))
    }

    private func draw(_ step: MedalClimb.Frame.Step, _ box: CGRect, _ context: GraphicsContext) {
        if step.glow > 0 { context.fill(Path(box), with: .color(step.medal.colour.opacity(step.glow))) }
        let side = WholePixelImage.side(within: 68.0 / 3 * place.scale, grid: 17, displayScale: displayScale) / place.scale
        guard let holder = step.holder else {
            var unwon = context
            unwon.addFilter(.colorMatrix(.unwon))
            unwon.draw(art[step.medal.coin], in: CGRect(x: place.whole(box.midX - side / 2), y: box.minY + 12, width: side, height: side))
            return
        }
        let words = Text(MedalWords.pace(holder, kind: kind)).font(IronroadStyle.gameFont(size: 22))
        let face = context.resolve(words.foregroundStyle(IronroadStyle.cream)), shadow = context.resolve(words.foregroundStyle(.black))
        let width = side + 6 + face.measure(in: box.size).width
        let left = place.whole(box.midX - width / 2), middle = box.minY + 12 + side / 2
        context.draw(art[step.medal.coin], in: CGRect(x: left, y: box.minY + 12, width: side, height: side))
        context.draw(shadow, at: CGPoint(x: left + side + 8, y: middle + 2), anchor: .leading)
        context.draw(face, at: CGPoint(x: left + side + 6, y: middle), anchor: .leading)
    }

    /// The sun behind whoever won gold, turning slowly.
    private func rays(_ context: GraphicsContext) {
        let middle = CGPoint(x: frame.glowCentre.x, y: frame.glowCentre.y), yellow = Medal.gold.colour.opacity(frame.rays / 3)
        var rays = Path()
        for ray in 0..<15 {
            // Clockwise from the top, 9 degrees of light in every 24.
            let start = Angle.degrees(Double(ray) * 24 + frame.raysDegrees - 90)
            rays.move(to: middle)
            rays.addArc(center: middle, radius: 300, startAngle: start, endAngle: start + .degrees(9), clockwise: false)
            rays.closeSubpath()
        }
        context.fill(rays, with: .radialGradient(
            Gradient(stops: [.init(color: yellow, location: 0), .init(color: yellow, location: 0.17), .init(color: yellow.opacity(0), location: 1)]),
            center: middle, startRadius: 0, endRadius: 293))
    }

    /// Dark behind the clock and behind the words.
    private func shadows(_ context: GraphicsContext) {
        let all = place.all
        context.fill(Path(CGRect(x: all.minX, y: all.minY, width: all.width, height: 72)), with: .linearGradient(
            Gradient(colors: [Self.dark.opacity(0.8), Self.dark.opacity(0)]), startPoint: all.origin, endPoint: CGPoint(x: all.minX, y: all.minY + 72)))
        var oval = context
        oval.clip(to: Path(CGRect(x: all.minX, y: all.minY, width: all.width, height: 300 - all.minY)))
        oval.translateBy(x: 90, y: 100)
        oval.scaleBy(x: 330 / 170, y: 1)
        let shade = Self.dark.opacity(0.77)
        oval.fill(Path(ellipseIn: CGRect(x: -170, y: -170, width: 340, height: 340)), with: .radialGradient(
            Gradient(stops: [.init(color: shade, location: 0), .init(color: shade, location: 0.3), .init(color: Self.dark.opacity(0), location: 1)]),
            center: .zero, startRadius: 0, endRadius: 170))
    }
}
