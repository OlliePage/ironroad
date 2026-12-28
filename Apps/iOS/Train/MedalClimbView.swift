import IronroadCore
import SwiftUI

/// The climb up the steps when a medal is won, laid over the top of the finish
/// with the rest of the page dimmed. It plays once, a tap goes to its end, and
/// it leaves the medal and its words at the foot of the map.
struct MedalClimbView: View {
    let climb: MedalClimb
    let kind: MedalKind
    var ended: () -> Void = {}

    @State private var art: MedalClimbArt?
    @State private var started: Date?
    @State private var isOver = false
    @Environment(\.workoutMoment) private var moment
    @Environment(\.celebrationFeedback) private var feedback

    var body: some View {
        GeometryReader { proxy in
            let scale = proxy.size.width / MedalClimb.width
            TimelineView(.animation(paused: isOver || moment != nil)) { timeline in
                if let art {
                    let frame = climb.frame(at: moment ?? (isOver ? climb.seconds : started.map(timeline.date.timeIntervalSince) ?? 0))
                    ZStack(alignment: .topLeading) {
                        MedalClimbScene(frame: frame, art: art, medal: climb.win.medal, kind: kind, scale: scale)
                        if let prize = frame.prize { words(frame, prize, scale) }
                    }
                }
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture(perform: finish)
        .allowsHitTesting(!isOver)
        .task { await play() }
        .accessibilityIdentifier("train.medal.climb")
    }

    private func finish() {
        guard !isOver else { return }
        isOver = true
        ended()
    }

    private func play() async {
        // Its clock starts once there is something to see, or the run in would be missed.
        art = await MedalClimbArt.load()
        guard moment == nil else { return }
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

    private func words(_ frame: MedalClimb.Frame, _ prize: MedalClimb.Frame.Prize, _ scale: CGFloat) -> some View {
        let settled = frame.settled, title = MedalWords.title(climb.win, kind: kind)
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
        .offset(x: (prize.corner.x + prize.width + 12) * scale, y: (prize.corner.y + (prize.height - (62 - 12 * settled)) / 2) * scale)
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

/// The climb's pictures, unpacked before it starts.
private struct MedalClimbArt: Sendable {
    private let pictures: [String: UIImage]

    static func load() async -> MedalClimbArt {
        let names = ["TrainRunFar", "TrainRunGround", "TrainRunPaused", "TrainRunStride", "TrainRunFireworks", "TrainMedalSteps"]
            + Medal.allCases.flatMap { [$0.picture, $0.coin] }
        var pictures: [String: UIImage] = [:]
        for name in names { pictures[name] = await UIImage(named: name)?.byPreparingForDisplay() }
        return MedalClimbArt(pictures: pictures)
    }

    subscript(name: String) -> Image { Image(uiImage: pictures[name] ?? UIImage()).interpolation(.none) }
}

/// One moment of the climb, all but its words.
private struct MedalClimbScene: View {
    let frame: MedalClimb.Frame
    let art: MedalClimbArt
    let medal: Medal
    let kind: MedalKind
    let scale: CGFloat

    private static let dark = Color(hex: 0x141109)
    private static let picture = CGRect(x: 0, y: 0, width: MedalClimb.width, height: MedalClimb.height)

    var body: some View {
        Canvas { context, size in
            let below = CGRect(x: 0, y: Self.picture.maxY * scale, width: size.width, height: max(0, size.height - Self.picture.maxY * scale))
            context.fill(Path(below), with: .color(Self.dark.opacity(frame.shade)))
            context.scaleBy(x: scale, y: scale)
            if frame.scene > 0 {
                var picture = context
                picture.clip(to: Path(Self.picture))
                picture.opacity = frame.scene
                picture.drawLayer(content: scene)
            }
            if frame.settled > 0 {
                let foot = CGRect(x: 0, y: 204, width: Self.picture.width, height: 116)
                context.fill(Path(foot), with: .linearGradient(
                    Gradient(colors: [Self.dark.opacity(0), Self.dark.opacity(frame.settled)]),
                    startPoint: CGPoint(x: 0, y: 204), endPoint: CGPoint(x: 0, y: 299)))
                // The map ends there and the steps go on below it, so what is left of them darkens too.
                let grass = CGRect(x: 0, y: 320, width: Self.picture.width, height: Self.picture.maxY - 320)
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
                var spinning = context
                spinning.translateBy(x: prize.corner.x + prize.width / 2, y: prize.corner.y)
                // Both its faces have the number, so it is never seen backwards.
                spinning.scaleBy(x: max(abs(prize.turn), 0.05), y: 1)
                spinning.draw(art[medal.picture], in: CGRect(x: -prize.width / 2, y: 0, width: prize.width, height: prize.height))
            }
        }
    }

    private func scene(_ context: inout GraphicsContext) {
        context.fill(Path(Self.picture), with: .color(Self.dark))
        context.draw(art["TrainRunFar"], in: CGRect(x: -653, y: -8, width: 1_072, height: 360))
        if frame.rays > 0 { rays(context) }
        shadows(context)
        for firework in frame.fireworks {
            cut(context, "TrainRunFireworks", of: 34, showing: firework.drawing,
                in: CGRect(x: firework.corner.x, y: firework.corner.y, width: 240, height: 240))
        }
        context.draw(art["TrainRunGround"], in: CGRect(x: -40, y: 322, width: 536, height: 132))
        context.draw(art["TrainMedalSteps"], in: CGRect(x: 84, y: 244, width: 320, height: 112))
        for (step, box) in zip(frame.steps, Self.blocks) { draw(step, box, context) }
        let glow = CGPoint(x: frame.glowCentre.x, y: frame.glowCentre.y)
        context.fill(Path(CGRect(x: glow.x - 120, y: glow.y - 120, width: 240, height: 240)), with: .radialGradient(
            Gradient(colors: [medal.colour.opacity(0.8 * frame.glow), medal.colour.opacity(0)]), center: glow, startRadius: 0, endRadius: 115))
        for ghost in frame.ghosts {
            var tinted = context
            tinted.opacity = ghost.opacity
            tinted.addFilter(.colorMatrix(ghost.medal.tint))
            tinted.draw(art["TrainRunPaused"], in: Self.figure(ghost.feet))
        }
        if let stride = frame.stride {
            cut(context, "TrainRunStride", of: 12, showing: stride, in: Self.figure(frame.you))
        } else {
            context.draw(art["TrainRunPaused"], in: Self.figure(frame.you))
        }
    }

    /// Where the three stand in the picture of the steps, from bronze up.
    private static let blocks = [CGRect(x: 84, y: 316, width: 100, height: 40), CGRect(x: 184, y: 280, width: 100, height: 76),
                                 CGRect(x: 284, y: 244, width: 118, height: 112)]

    private static func figure(_ feet: MedalClimb.Point) -> CGRect { CGRect(x: feet.x - 72, y: feet.y - 110, width: 144, height: 112) }

    /// One drawing out of a row of them.
    private func cut(_ context: GraphicsContext, _ name: String, of count: Int, showing index: Int, in box: CGRect) {
        var cut = context
        cut.clip(to: Path(box))
        cut.draw(art[name], in: CGRect(x: box.minX - box.width * CGFloat(index), y: box.minY, width: box.width * CGFloat(count), height: box.height))
    }

    private func draw(_ step: MedalClimb.Frame.Step, _ box: CGRect, _ context: GraphicsContext) {
        if step.glow > 0 { context.fill(Path(box), with: .color(step.medal.colour.opacity(step.glow))) }
        let side = 68.0 / 3
        guard let holder = step.holder else {
            var unwon = context
            unwon.addFilter(.colorMatrix(.unwon))
            unwon.draw(art[step.medal.coin], in: CGRect(x: box.midX - side / 2, y: box.minY + 12, width: side, height: side))
            return
        }
        let words = Text(MedalWords.pace(holder, kind: kind)).font(IronroadStyle.gameFont(size: 22))
        let face = context.resolve(words.foregroundStyle(IronroadStyle.cream)), shadow = context.resolve(words.foregroundStyle(.black))
        let width = side + 6 + face.measure(in: box.size).width
        let left = box.midX - width / 2, middle = box.minY + 12 + side / 2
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
        context.fill(Path(CGRect(x: 0, y: 0, width: Self.picture.width, height: 72)), with: .linearGradient(
            Gradient(colors: [Self.dark.opacity(0.8), Self.dark.opacity(0)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: 72)))
        var oval = context
        oval.clip(to: Path(CGRect(x: 0, y: 0, width: Self.picture.width, height: 300)))
        oval.translateBy(x: 90, y: 100)
        oval.scaleBy(x: 330 / 170, y: 1)
        let shade = Self.dark.opacity(0.77)
        oval.fill(Path(ellipseIn: CGRect(x: -170, y: -170, width: 340, height: 340)), with: .radialGradient(
            Gradient(stops: [.init(color: shade, location: 0), .init(color: shade, location: 0.3), .init(color: Self.dark.opacity(0), location: 1)]),
            center: .zero, startRadius: 0, endRadius: 170))
    }
}
