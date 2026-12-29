import IronroadCore
import SwiftUI

/// You, and whoever is on the map with you. All their metres count along the map's own way, laps and all.
struct MapRunners: Equatable {
    struct Coin: Equatable {
        let medal: Medal
        var metres: Double
        /// You less them: below nothing when they are in front.
        let gap: Double
    }

    var you: Double
    /// Whoever you race: their name, how far you are in front of them, and where they are.
    var name: String?
    var gap = 0.0
    var ghost: Double?
    /// The medal whoever you race holds. They are one mark, and it is the medal's coin.
    var ghostMedal: Medal?
    /// The others that run along.
    var medals: [Coin] = []

    init(you: Double) { self.you = you }

    /// By the readings, as everything on the map is. The road runs on a little between two of them.
    init(_ body: RunBody, at now: Date, offset: Double) {
        let you = (body.metres ?? 0) + offset
        self.you = you
        guard let race = body.race, race.isMeasured else { return }
        let instant = race.instant(atRaceSeconds: body.clock.raceSeconds(at: now))
        name = instant.name
        gap = instant.gap
        let main = instant.ghosts.first(where: \.isMain)
        ghost = main.map { you - instant.gap(to: $0) }
        ghostMedal = main?.medal
        medals = instant.medals.compactMap { runner in
            let gap = instant.gap(to: runner)
            return runner.medal.map { Coin(medal: $0, metres: you - gap, gap: gap) }
        }
    }

    /// Everybody who stands on it as a coin.
    var coins: [Coin] {
        guard let ghost, let ghostMedal else { return medals }
        return medals + [Coin(medal: ghostMedal, metres: ghost, gap: you - ghost)]
    }

    /// Part of the way to the next. What is written is the next one's already.
    func towards(_ next: MapRunners, _ share: Double) -> MapRunners {
        func between(_ from: Double, _ to: Double) -> Double { from + (to - from) * share }
        var runners = next
        runners.you = between(you, next.you)
        if let ghost, let there = next.ghost { runners.ghost = between(ghost, there) }
        runners.medals = next.medals.map { coin in
            var coin = coin
            if let last = medals.first(where: { $0.medal == coin.medal }) { coin.metres = between(last.metres, coin.metres) }
            return coin
        }
        return runners
    }
}

/// How much larger things stand on it than on an iPhone: whoever is there, and the dot of each kilometre.
struct MapSizes: Equatable {
    var marks = 1.0
    var dots = 1.0
    /// The badge's letters, in points.
    var words = 20.0
    /// The small square in an iPad's corner has no room for a word.
    var hasWords = true
    /// Across a medal's coin: whole pixels of the screen to each of its 17.
    var coin = 68.0 / 3
    /// How far coins step off the road, and from when.
    var steps = MarkerStack.Steps(touching: 20, first: 17, each: 11)

    static let phone = MapSizes()
    static let pad = MapSizes(marks: 1.6, dots: 2.2, words: 26, coin: 34, steps: .init(touching: 40, first: 33, each: 21))
    static let corner = MapSizes(marks: 1.35, dots: 1.35, hasWords: false, coin: 25.5, steps: .init(touching: 23, first: 19, each: 12))
}

/// A page of the map with the run on it: the still pictures, the ink as far as you have got, and you. It knows metres along a
/// road and nothing of what is done on it. Nothing here moves by itself: a new picture is drawn when somebody has moved, and
/// only what moved is drawn again.
struct InkedMapView: View {
    let page: RunMap.Page
    let activity: ActivityType
    let runners: MapRunners
    var sizes = MapSizes.phone
    /// Over: no marks stand on it, and it shows where the run ended.
    var isOver = false
    /// What lies over part of it. No flag is planted where that would cut it, but for a level's that has its name beside it.
    var covered: CGRect?

    private var layout: InkedMapLayout { page.pictures.layout }

    var body: some View {
        let marker = page.marker(runners.you)
        ZStack {
            picture(page.pictures.land)
            InkedMapRocks(layout: layout, levels: page.levels)
            InkedMapWay(pictures: page.pictures, marker: marker)
            picture(page.pictures.over)
            // Where you are matters to it only at the end, and on a new route, which has no dots in front of you.
            InkedMapNames(page: page, activity: activity, sizes: sizes, isOver: isOver, covered: covered, end: isOver || !layout.isWhole ? marker : 0)
            if !isOver { InkedMapMarks(page: page, runners: runners, sizes: sizes) }
        }
        // A lap begun again is a dry map, and the ink does not run back round it.
        .id(page.lapID(runners.you))
        .transition(.opacity)
        .clipped()
    }

    private func picture(_ image: CGImage) -> some View { Image(decorative: image, scale: 1).resizable().interpolation(.high) }
}

/// The mountains that have been reached, in red over the brown.
private struct InkedMapRocks: View {
    let layout: InkedMapLayout
    let levels: MapLevels

    var body: some View {
        Canvas { context, size in
            let unit = Double(size.width) / 1_000
            for peak in layout.country.peaks where levels.isReached(peak) {
                let frame = peak.rock.frame
                var one = context
                one.translateBy(x: frame.middle.x * unit, y: frame.middle.y * unit)
                if peak.rock.isFlipped { one.scaleBy(x: -1, y: 1) }
                let box = CGRect(x: -frame.width * unit / 2, y: -frame.height * unit / 2, width: frame.width * unit, height: frame.height * unit)
                one.draw(Image(InkedMapArt.name(of: peak, isReached: true)).interpolation(.high), in: box)
            }
        }
    }
}

/// The road as far as you have got, soaked in red. A new route has no road yet but the part that has been run.
private struct InkedMapWay: View {
    let pictures: InkedMapPictures
    /// Metres along this lap.
    let marker: Double

    var body: some View {
        Canvas { context, size in
            let unit = Double(size.width) / 1_000
            context.scaleBy(x: unit, y: unit)
            let pieces = pictures.layout.way.pieces(upTo: marker)
            var all = Path(), again = Path()
            for piece in pieces {
                let line = piece.points.map { CGPoint(x: $0.x, y: $0.y) }
                all.addLines(line)
                if piece.pass > 1 { again.addLines(line) }
            }
            func line(_ width: Double) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
            if let ink = pictures.ink {
                context.clipToLayer { $0.stroke(all, with: .color(.black), style: line(20)) }
                context.draw(Image(decorative: ink, scale: 1).interpolation(.high), in: CGRect(x: 0, y: 0, width: 1_000, height: Double(size.height) / unit))
            } else {
                context.stroke(all, with: .color(Color(hex: 0x3E2614).opacity(0.18)), style: line(21))
                context.stroke(all, with: .color(Color(hex: 0x3E2614).opacity(0.7)), style: line(17))
                context.stroke(all, with: .color(Color(hex: 0xD5B98D)), style: line(14.5))
                context.stroke(all, with: .color(Color(hex: 0xA63825).opacity(0.82)), style: line(13))
            }
            // Over the same road again, and the ink is deeper.
            context.stroke(again, with: .color(Color(hex: 0x5A140C).opacity(0.38)), style: line(11))
        }
    }
}

/// What is written and planted on the map: a flag and a name for each mountain, a flag at the start and a dot for each kilometre.
private struct InkedMapNames: View {
    let page: RunMap.Page
    let activity: ActivityType
    let sizes: MapSizes
    let isOver: Bool
    let covered: CGRect?
    let end: Double

    private static let pole = Color(hex: 0x30190D), cream = Color(hex: 0xF6E6C4), red = Color(hex: 0xBE341E)

    var body: some View {
        Canvas { context, size in
            let layout = page.pictures.layout, unit = Double(size.width) / 1_000, way = layout.way
            func spot(_ point: PagePoint) -> CGPoint { CGPoint(x: point.x * unit, y: point.y * unit) }
            for metres in MapMarks.dots(activity, upTo: layout.isWhole ? page.course.lapMetres : end) {
                let place = spot(way.point(atMetres: metres))
                func dot(_ radius: Double) -> Path { Path(ellipseIn: CGRect(x: place.x - radius, y: place.y - radius, width: 2 * radius, height: 2 * radius)) }
                context.fill(dot(3.6 * sizes.dots), with: .color(Self.pole))
                context.fill(dot(2.2 * sizes.dots), with: .color(Self.cream))
            }
            if let first = way.points.first {
                let foot = spot(first), tall = 18 * sizes.marks
                if !isCut(foot, tall) { flag(at: foot, tall: tall, colour: Self.red, context) }
            }
            if isOver { ring(from: way, spot, unit, context) }
            for peak in layout.country.peaks {
                let foot = spot(peak.summit), tall = 1.2 * StandingPeak.flag * unit
                if sizes.hasWords || !isCut(foot, tall) { flag(at: foot, tall: tall, colour: page.levels.isReached(peak) ? Self.red : nil, context) }
                if sizes.hasWords, let words = page.levels.words(peak) { name(words, in: peak.name, unit, context) }
            }
        }
    }

    /// An open ring where it ended, if that is somewhere else than it began.
    private func ring(from way: MapRoad, _ spot: (PagePoint) -> CGPoint, _ unit: Double, _ context: GraphicsContext) {
        let last = way.point(atMetres: end)
        guard let first = way.points.first, first.distance(to: last) / page.pictures.layout.page.scale > 60 else { return }
        let place = spot(last), circle = Path(ellipseIn: CGRect(x: place.x - 5.5, y: place.y - 5.5, width: 11, height: 11))
        context.stroke(circle, with: .color(Self.pole), lineWidth: 5)
        context.stroke(circle, with: .color(Self.cream), lineWidth: 2)
    }

    private func isCut(_ foot: CGPoint, _ tall: Double) -> Bool {
        let box = CGRect(x: foot.x, y: foot.y - tall, width: tall * 0.6, height: tall)
        return covered?.intersects(box.insetBy(dx: -2 * sizes.marks, dy: -2 * sizes.marks)) == true
    }

    /// A pole on this place, with a swallow-tailed flag: filled, or only its outline.
    private func flag(at foot: CGPoint, tall: Double, colour: Color?, _ context: GraphicsContext) {
        let top = Double(foot.y) - tall, bottom = top + tall * 0.42
        let near = Double(foot.x) + 1, line = 1.2 * sizes.marks, far = near + tall * 0.6, notch = near + tall * 0.44
        let corners = [CGPoint(x: near, y: top), CGPoint(x: far, y: top), CGPoint(x: notch, y: (top + bottom) / 2), CGPoint(x: far, y: bottom),
                       CGPoint(x: near, y: bottom)]
        let cloth = Path { path in
            path.addLines(corners)
            path.closeSubpath()
        }
        if let colour { context.fill(cloth, with: .color(colour)) }
        context.stroke(cloth, with: .color(Self.pole), lineWidth: line)
        context.stroke(Path { $0.addLines([foot, CGPoint(x: foot.x, y: top - 1)]) }, with: .color(Self.pole), lineWidth: 2 * line)
    }

    /// Both lines in the room kept for them. A long name is set smaller, and never runs out of it.
    private func name(_ words: (name: String, levels: String), in room: PageBox, _ unit: Double, _ context: GraphicsContext) {
        let middle = room.middle.x * unit, rim = 1.5 * sizes.marks
        let lines: [(String, [Double], Double)] = [(words.name, [40, 33, 27, 22], 0.2), (words.levels, [53, 40, 33], 0.8)]
        for (text, sizes, down) in lines {
            var drawn = Text(verbatim: text).font(IronroadStyle.gameFont(size: sizes[0] * unit))
            for size in sizes {
                drawn = Text(verbatim: text).font(IronroadStyle.gameFont(size: size * unit))
                if context.resolve(drawn).measure(in: CGSize(width: 1_000, height: 200)).width <= room.width * unit * 1.06 { break }
            }
            let level = (room.top + room.height * down) * unit
            let edge = context.resolve(drawn.foregroundStyle(Self.pole))
            for x in [-rim, 0, rim] {
                for y in [-rim, 0, rim] where x != 0 || y != 0 { context.draw(edge, at: CGPoint(x: middle + x, y: level + y)) }
            }
            context.draw(drawn.foregroundStyle(Self.cream), at: CGPoint(x: middle, y: level))
        }
    }
}

/// You, whoever you race, and the badge that says how far apart you are.
private struct InkedMapMarks: View {
    let page: RunMap.Page
    let runners: MapRunners
    let sizes: MapSizes

    private static let rim = Color(hex: 0x33414E)
    private var square: Double { 18 * sizes.marks }
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Canvas { context, size in
            let layout = page.pictures.layout, unit = Double(size.width) / 1_000
            func spot(_ along: Double) -> CGPoint {
                let point = page.point(along)
                return CGPoint(x: point.x * unit, y: point.y * unit)
            }
            medals(context, spot)
            // On a new route nobody in front has a road to stand on. The badge still says how far off they are.
            if let ghost = runners.ghost, runners.ghostMedal == nil, layout.isWhole || runners.gap >= 0 {
                let place = spot(ghost), reach = 6 * sizes.marks
                let circle = Path(ellipseIn: CGRect(x: place.x - reach, y: place.y - reach, width: 2 * reach, height: 2 * reach))
                context.fill(circle, with: .color(JourneyScene.ghostName))
                context.stroke(circle, with: .color(Self.rim), lineWidth: 2 * sizes.marks)
            }
            let here = spot(runners.you), side = square
            let box = CGRect(x: here.x - side / 2, y: here.y - side / 2, width: side, height: side)
            context.fill(Path(box), with: .color(IronroadStyle.background))
            context.fill(Path(box.insetBy(dx: side / 6, dy: side / 6)), with: .color(IronroadStyle.figure))
            if sizes.hasWords { badge(beside: here, size, unit, context) }
        }
        .allowsHitTesting(false)
    }

    /// Each at its own place on the road. One that you would hide, or another, steps off it: up when it is in front of you and
    /// down when it is behind, and the nearest to you lies on top.
    private func medals(_ context: GraphicsContext, _ spot: (Double) -> CGPoint) {
        func point(_ along: Double) -> PagePoint {
            let place = spot(along)
            return PagePoint(x: place.x, y: place.y)
        }
        // On a new route nobody in front has a road to stand on.
        let coins = runners.coins.filter { page.pictures.layout.isWhole || $0.gap >= 0 }.sorted { abs($0.gap) > abs($1.gap) }
        let places = MarkerStack.place(coins.map { point($0.metres) }, gaps: coins.map(\.gap), you: point(runners.you), by: sizes.steps)
        let side = WholePixelImage.side(within: sizes.coin, grid: 17, displayScale: displayScale)
        for (coin, place) in zip(coins, places) {
            func whole(_ middle: CGFloat) -> CGFloat { ((middle - side / 2) * displayScale).rounded() / displayScale }
            context.draw(Image(coin.medal.coin).interpolation(.none), in: CGRect(x: whole(place.x), y: whole(place.y), width: side, height: side))
        }
    }

    private func badge(beside place: CGPoint, _ size: CGSize, _ unit: Double, _ context: GraphicsContext) {
        guard let name = runners.name else { return }
        let colour = runners.gap.rounded() < 0 ? IronroadStyle.lagging : IronroadStyle.progress
        let gap = IronroadStyle.numberText(RaceWords.gap(runners.gap), size: sizes.words).foregroundStyle(colour)
        let words = context.resolve(Text("\(Text(verbatim: name).foregroundStyle(JourneyScene.ghostName)) \(gap)").font(IronroadStyle.gameFont(size: sizes.words)))
        let room = words.measure(in: CGSize(width: size.width - 32, height: 60))
        let page = PageBox(left: 0, top: 0, right: size.width, bottom: size.height)
        let names = self.page.pictures.layout.country.peaks.map { peak in
            PageBox(left: peak.name.left * unit, top: peak.name.top * unit, right: peak.name.right * unit, bottom: peak.name.bottom * unit)
        }
        let box = MapMarks.badge(width: room.width + 16, height: room.height + 3, beside: PagePoint(x: place.x, y: place.y), reach: square / 2,
                                 in: page, avoiding: names)
        let frame = CGRect(x: box.left, y: box.top, width: box.width, height: box.height)
        context.fill(Path(roundedRect: frame, cornerRadius: 4), with: .color(IronroadStyle.background.opacity(0.77)))
        context.draw(words, in: CGRect(x: frame.minX + 8, y: frame.minY + 1, width: room.width, height: room.height))
    }
}

private extension MapLevels {
    private func mountain(_ peak: StandingPeak) -> LevelMountain? { mountains.first { $0.skill.rawValue == peak.id } }

    func isReached(_ peak: StandingPeak) -> Bool { mountain(peak).map { $0.isReached(at: now[$0.skill] ?? $0.from) } ?? false }

    func words(_ peak: StandingPeak) -> (name: String, levels: String)? {
        mountain(peak).map { ($0.skill.displayName, $0.levels(at: now[$0.skill] ?? $0.from)) }
    }
}

// MARK: - Where it is shown

/// The map of the run that is going, or is held, whatever its size.
struct LiveMap: View {
    let run: RunBody
    let desk: RunDesk
    var sizes = MapSizes.phone
    var covered: CGRect?
    @Environment(\.workoutInstant) private var still

    var body: some View {
        let shown = desk.map.shown
        ZStack {
            IronroadStyle.background
            if let page = desk.map.page, page.runID == run.runID, !page.isOver, let shown {
                InkedMapView(page: page, activity: run.activity, runners: shown, sizes: sizes, covered: covered)
            }
        }
        .animation(still == nil ? .easeInOut(duration: 0.4) : nil, value: shown.flatMap { desk.map.page?.lapID($0.you) })
    }
}

/// Keeps the map up with the run for as long as it can be seen, and no longer. With the iPhone locked, the app put away or
/// another view chosen, nothing of it is read, laid or drawn.
struct FollowsMap: ViewModifier {
    let run: RunBody
    /// Nil where there is no map to keep.
    let desk: RunDesk?
    /// Of the whole map, in points.
    let size: CGSize
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.workoutInstant) private var still
    @Environment(\.displayScale) private var displayScale

    /// With any of it changed the map is brought up at once: a ghost just chosen is where it should be before the finger is gone.
    private struct Asked: Equatable {
        let isSeen: Bool
        let size: CGSize
        let ghost: Ghost?
        let isHeld: Bool
    }

    func body(content: Content) -> some View {
        let asked = Asked(isSeen: desk != nil && scenePhase == .active, size: size, ghost: run.race?.race.ghost, isHeld: run.clock.isPaused)
        content.task(id: asked) {
            guard asked.isSeen else { return }
            await desk?.followMap(still: still, size: size, scale: displayScale)
        }
    }
}

/// The map in the road's place on iPhone, while a run goes or is held.
struct TrainRunMap: View {
    let run: RunBody
    let desk: RunDesk
    @State private var size = CGSize.zero

    var body: some View {
        LiveMap(run: run, desk: desk)
            .overlay(alignment: .top) {
                // It comes out of the dark under the clock, as on the board.
                LinearGradient(colors: [IronroadStyle.background, IronroadStyle.background.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 40)
            }
            .onGeometryChange(for: CGSize.self, of: \.size) { size = $0 }
            .modifier(FollowsMap(run: run, desk: desk, size: size))
            .containerIdentifier("train.run.map")
    }
}

/// The picture at the end of a run: where it went, if that is known. Anywhere else it is `place`.
struct RunFinishPicture<Place: View>: View {
    let reading: RunReading
    @ViewBuilder let place: Place
    @State private var size = CGSize.zero
    /// It could not be drawn, or not in time.
    @State private var hasNone = false
    @Environment(RunDesk.self) private var desk: RunDesk?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase

    private struct Asked: Equatable {
        let size: CGSize
        let isSeen: Bool
    }

    /// Only GPS leaves a route, and one that hardly went anywhere is no picture.
    private var expectsMap: Bool {
        guard reading.body.distanceSource == .gps, (reading.body.distance ?? 0) >= RunMap.shortest else { return false }
        return page != nil || desk?.hasRoute == true
    }
    private var page: RunMap.Page? {
        desk?.map.page.flatMap { $0.runID == reading.body.runID && $0.isOver && $0.course.ground == .route ? $0 : nil }
    }

    var body: some View {
        if expectsMap, !hasNone {
            ZStack {
                IronroadStyle.background
                if let page {
                    InkedMapView(page: page, activity: reading.body.activity, runners: MapRunners(you: (reading.body.distance ?? 0) + page.offset), isOver: true)
                }
            }
            .containerIdentifier("train.run.map")
            .animation(.easeInOut(duration: 0.4), value: page == nil)
            .onGeometryChange(for: CGSize.self, of: \.size) { size = $0 }
            .task(id: Asked(size: size, isSeen: scenePhase == .active)) {
                guard size.width > 0, scenePhase == .active else { return }
                // Save waits for none of this.
                for _ in 0..<8 where page == nil {
                    await desk?.updateMap(at: .now, size: size, scale: displayScale)
                    if page == nil { do { try await Task.sleep(for: .milliseconds(250)) } catch { return } }
                }
                hasNone = page == nil
            }
        } else {
            place
        }
    }
}
