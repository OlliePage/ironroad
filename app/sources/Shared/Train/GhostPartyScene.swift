import IronroadCore
import SwiftUI

/// What the winner's party is drawn from: the road, the player's own figure and
/// the fireworks that there are already, and that figure with its arms in the air
/// or hanging.
struct GhostPartyArt: Sendable {
    fileprivate let far: UIImage, ground: UIImage, lost: FigureArt
    fileprivate let stride: FigureArt, cheers: FigureArt, fireworks: [UIImage]

    static let poses = ["TrainGhostBeaten", "TrainRunStride", "TrainGhostCheer"]

    func wearing(_ dressed: [String: FigureArt]) -> GhostPartyArt {
        GhostPartyArt(far: far, ground: ground, lost: dressed["TrainGhostBeaten"] ?? lost,
                      stride: dressed["TrainRunStride"] ?? stride, cheers: dressed["TrainGhostCheer"] ?? cheers, fireworks: fireworks)
    }

    static func load(_ body: OwnBody?) async -> GhostPartyArt {
        await Task.detached(priority: .userInitiated) {
            GhostPartyArt(far: JourneyArt.picture("TrainRunFar"), ground: JourneyArt.picture("TrainRunGround"), lost: OwnBodyArt.shipped.figure("TrainGhostBeaten", of: body),
                          stride: OwnBodyArt.shipped.figure("TrainRunStride", of: body), cheers: OwnBodyArt.shipped.figure("TrainGhostCheer", of: body),
                          fireworks: JourneyArt.strip("TrainRunFireworks", of: JourneyFrame.bursts.drawings))
        }.value
    }
}

/// One moment of it. The ghost is the pale blue it is on the road, or its medal's metal.
struct GhostPartyScene: View {
    let frame: GhostParty.Frame
    let art: GhostPartyArt
    /// The metal of the ghost.
    let medal: Medal?
    let winner: GhostParty.Winner
    /// Points in one of the art's pixels.
    let scale: CGFloat
    @Environment(\.displayScale) private var displayScale

    /// Art pixels from the foot of the scene to where everybody stands.
    private static let feet: CGFloat = 16

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: 0x2B2B45)))
            let line = size.height - Self.feet * scale
            row(art.far, 536, 180, top: line - 180 * scale, size, context)
            row(art.ground, 268, 66, top: line - 15 * scale, size, context)
            // A sky darker than the ghost, so that it is the brightest thing there.
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(IronroadStyle.background.opacity(0.34)))
            if let first = frame.figures.last, frame.words > 0, winner != .nobody { glow(first, line, context) }
            for firework in frame.fireworks {
                let side = 120 * scale, box = CGRect(x: firework.x * scale - side / 2, y: size.height - firework.up * scale - side / 2, width: side, height: side)
                context.draw(pixels(art.fireworks[min(firework.drawing, art.fireworks.count - 1)]), in: whole(box))
            }
            for figure in frame.figures { draw(figure, line, context) }
            for paper in frame.confetti {
                let box = CGRect(x: paper.x * scale, y: size.height - paper.up * scale, width: paper.width * scale, height: paper.height * scale)
                context.fill(Path(whole(box)), with: .color(paper.colour.shown(for: winner, medal: medal)))
            }
        }
    }

    /// Whoever's day it is.
    private var own: Color { GhostParty.Paper.Colour.own.shown(for: winner, medal: medal) }

    private func glow(_ figure: GhostParty.Figure, _ line: CGFloat, _ context: GraphicsContext) {
        let middle = CGPoint(x: figure.x * scale, y: line - 30 * scale), reach = 62 * scale
        context.fill(Path(ellipseIn: CGRect(x: middle.x - reach, y: middle.y - reach, width: 2 * reach, height: 2 * reach)), with: .radialGradient(
            Gradient(colors: [own.opacity(0.5 * frame.words), own.opacity(0)]), center: middle, startRadius: 0, endRadius: reach))
    }

    private func draw(_ figure: GhostParty.Figure, _ line: CGFloat, _ context: GraphicsContext) {
        let art: FigureArt, drawing: Int, height: CGFloat
        switch figure.pose {
        case .stands: (art, drawing, height) = (self.art.lost, 0, 56)
        case .beaten: (art, drawing, height) = (self.art.lost, 1, 56)
        case .strides(let step): (art, drawing, height) = (self.art.stride, step % self.art.stride.drawings.count, 56)
        case .cheers(let step): (art, drawing, height) = (self.art.cheers, step % self.art.cheers.drawings.count, 68)
        }
        var own = context
        if figure.isGhost {
            own.opacity = 0.86
            own.addFilter(.colorMatrix(medal?.tint ?? .ghost))
        }
        // Its soles are on the last pixel but one of its picture.
        let box = art.box(whole(CGRect(x: (figure.x - 36) * scale, y: line - (height - 1 + figure.lift) * scale, width: 72 * scale, height: height * scale)))
        guard figure.isTurned else { return own.draw(art.image(drawing), in: box) }
        own.translateBy(x: box.midX, y: 0)
        own.scaleBy(x: -1, y: 1)
        own.draw(art.image(drawing), in: CGRect(x: -box.width / 2, y: box.minY, width: box.width, height: box.height))
    }

    /// One picture beside another, from edge to edge.
    private func row(_ image: UIImage, _ length: CGFloat, _ height: CGFloat, top: CGFloat, _ size: CGSize, _ context: GraphicsContext) {
        let picture = context.resolve(Image(uiImage: image).interpolation(.high))
        var left = (size.width - length * scale) / 2
        while left > 0 { left -= length * scale }
        while left < size.width {
            context.draw(picture, in: whole(CGRect(x: left, y: top, width: length * scale, height: height * scale)))
            left += length * scale
        }
    }

    private func pixels(_ image: UIImage) -> Image { Image(uiImage: image).interpolation(.none) }

    /// On the screen's own pixels, or the art would blur as it moves.
    private func whole(_ box: CGRect) -> CGRect {
        CGRect(x: (box.minX * displayScale).rounded() / displayScale, y: (box.minY * displayScale).rounded() / displayScale, width: box.width, height: box.height)
    }
}

extension GhostParty.Paper.Colour {
    fileprivate func shown(for winner: GhostParty.Winner, medal: Medal? = nil) -> Color {
        switch self {
        case .own: winner == .ghost ? medal?.colour ?? JourneyScene.ghostName : IronroadStyle.figure
        case .light: .white
        case .dark: winner == .ghost ? medal?.line ?? Color(hex: 0x86A9C6) : IronroadStyle.lagging
        }
    }
}

/// The confetti by itself, for a winner who is drawn somewhere else.
struct GhostPartyConfetti: View {
    let winner: GhostParty.Winner
    let joy: Double
    let began: Date
    /// Points in one of the art's pixels.
    var scale: CGFloat = 2

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let party = GhostParty(winner: winner, joy: joy, width: size.width / scale, height: size.height / scale)
                for paper in party.frame(at: party.arrives + max(0, timeline.date.timeIntervalSince(began))).confetti {
                    let box = CGRect(x: paper.x * scale, y: size.height - paper.up * scale, width: paper.width * scale, height: paper.height * scale)
                    context.fill(Path(box), with: .color(paper.colour.shown(for: winner)))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// The party as it goes on, with its moments told to whoever feels and hears them.
struct GhostPartyStage: View {
    let page: RaceFinish.Page
    let scale: CGFloat
    /// A photograph is of one moment.
    var heldAt: Double?
    /// The Watch's clock, in points.
    var clock: CGSize?
    /// Pictures a second. The Watch draws fewer.
    var pace = 1.0 / 60
    let felt: (GhostParty.Cue, GhostParty) -> Void
    /// The winner is in its place, and the words are up.
    @Binding var hasArrived: Bool
    @State private var art: (subject: Subject, pictures: GhostPartyArt)?
    @Environment(\.ownBody) private var ownBody
    @Environment(\.wardrobeScope) private var scope
    @State private var started: Date?

    private struct Subject: Equatable {
        let scope: String?
        let body: OwnBody?
    }

    var body: some View {
        GeometryReader { proxy in
            let corner = clock.map { GhostParty.Corner(width: $0.width / scale, height: $0.height / scale) }
            let party = GhostParty(page.end, width: proxy.size.width / scale, height: proxy.size.height / scale, corner: corner)
            let subject = Subject(scope: scope, body: ownBody)
            WardrobeFigures(poses: GhostPartyArt.poses) { dressed in
                TimelineView(.animation(minimumInterval: pace, paused: heldAt != nil)) { timeline in
                    if let art, art.subject.scope == subject.scope {
                        let since = heldAt ?? started.map(timeline.date.timeIntervalSince) ?? 0
                        let pictures = art.subject.body == subject.body ? art.pictures.wearing(dressed) : art.pictures
                        GhostPartyScene(frame: party.frame(at: since), art: pictures,
                                        medal: page.end.result.ghost.medal, winner: party.winner, scale: scale)
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { skip(party) }
            .task(id: subject) {
                let pictures = await GhostPartyArt.load(subject.body)
                if !Task.isCancelled { art = (subject, pictures) }
            }
            .task(id: art != nil) {
                if art != nil { await play(party) }
            }
        }
    }

    private func play(_ party: GhostParty) async {
        guard heldAt == nil else { return }
        // Left part way through and come back to.
        guard started == nil else { return arrive(party) }
        // Its clock starts once there is something to see.
        let began = Date.now
        started = began
        for (second, cue) in party.cues {
            try? await Task.sleep(for: .seconds(max(0, second - Date.now.timeIntervalSince(began))), tolerance: .zero)
            guard !Task.isCancelled, !hasArrived else { return }
            if cue == .arrive { arrive(party) } else { felt(cue, party) }
        }
        if party.cues.isEmpty { hasArrived = true }
    }

    private func arrive(_ party: GhostParty) {
        guard !hasArrived else { return }
        hasArrived = true
        felt(.arrive, party)
    }

    /// Touched, it goes straight to the winner in its place.
    private func skip(_ party: GhostParty) {
        guard started != nil, !hasArrived else { return }
        started = .now.addingTimeInterval(-party.arrives)
        arrive(party)
    }
}
