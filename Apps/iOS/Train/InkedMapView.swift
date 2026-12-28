import IronroadCore
import SwiftUI

/// Whoever is on the map with you. All their metres count along the map's own road.
struct MapRunners: Equatable {
    struct Coin: Equatable {
        let medal: Medal
        let metres: Double
        /// You less them: below nothing when they are in front.
        let gap: Double
    }

    /// Whoever you race: their name, how far you are in front of them, and where they are.
    var name: String?
    var gap = 0.0
    var ghost: Double?
    var medals: [Coin] = []

    init() {}

    /// By the readings, as everything on the map is. The road runs on a little between two of them.
    init(_ race: RaceState?, raceSeconds: Double, metres: Double) {
        guard let instant = race?.instant(atRaceSeconds: raceSeconds), race?.isMeasured == true else { return }
        name = instant.name
        gap = instant.gap
        ghost = instant.ghosts.first(where: \.isMain).map { metres - instant.gap(to: $0) }
        medals = instant.medals.compactMap { runner in
            let gap = instant.gap(to: runner)
            return runner.medal.map { Coin(medal: $0, metres: metres - gap, gap: gap) }
        }
    }
}

/// A page of the map with the run on it: the still pictures, the ink as far as you have got, and you. It knows metres along a
/// road and nothing of what is done on it.
struct InkedMapView: View {
    let page: RunMap.Page
    let activity: ActivityType
    let metres: Double
    var runners = MapRunners()
    /// Over: no marks stand on it, and it shows where the run ended.
    var isOver = false
    @Environment(\.workoutInstant) private var still

    private var layout: InkedMapLayout { page.pictures.layout }

    var body: some View {
        let progress = page.progress(metres: metres), isStill = still != nil || isOver
        // A new route is measured to every other second, and a known one to every second.
        let glide: Animation? = isStill ? nil : .linear(duration: layout.isWhole ? 1 : 2)
        ZStack {
            picture(page.pictures.land)
            InkedMapRocks(layout: layout, levels: page.levels)
            InkedMapWay(pictures: page.pictures, marker: progress.marker).animation(glide, value: progress.marker)
            picture(page.pictures.over)
            InkedMapNames(page: page, activity: activity, isOver: isOver, end: progress.marker)
            if !isOver {
                InkedMapMarks(page: page, runners: runners, you: progress.marker, ghost: runners.ghost.map(place) ?? progress.marker)
                    .animation(glide, value: progress.marker)
            }
        }
        // A lap begun again is a dry map, and the ink does not run back round it.
        .id(page.sheet(metres: metres))
        .transition(.opacity)
        .clipped()
        .containerIdentifier("train.run.map")
    }

    /// Metres of the run, as metres along this lap.
    private func place(_ metres: Double) -> Double { page.progress(metres: metres).marker }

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
private struct InkedMapWay: View, Animatable {
    let pictures: InkedMapPictures
    var marker: Double

    nonisolated var animatableData: Double {
        get { marker }
        set { marker = newValue }
    }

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
    let isOver: Bool
    let end: Double

    private static let pole = Color(hex: 0x30190D), cream = Color(hex: 0xF6E6C4), red = Color(hex: 0xBE341E)

    var body: some View {
        Canvas { context, size in
            let layout = page.pictures.layout, unit = Double(size.width) / 1_000, way = layout.way
            func spot(_ point: PagePoint) -> CGPoint { CGPoint(x: point.x * unit, y: point.y * unit) }
            for metres in MapMarks.dots(activity, upTo: layout.isWhole ? page.course.lapMetres : end) {
                let place = spot(way.point(atMetres: metres))
                func dot(_ radius: Double) -> Path { Path(ellipseIn: CGRect(x: place.x - radius, y: place.y - radius, width: 2 * radius, height: 2 * radius)) }
                context.fill(dot(3.6), with: .color(Self.pole))
                context.fill(dot(2.2), with: .color(Self.cream))
            }
            if let first = way.points.first { flag(at: spot(first), tall: 18, colour: Self.red, context) }
            if isOver { ring(from: way, spot, unit, context) }
            for peak in layout.country.peaks {
                let isReached = page.levels.isReached(peak)
                flag(at: spot(peak.summit), tall: 1.2 * StandingPeak.flag * unit, colour: isReached ? Self.red : nil, context)
                if let words = page.levels.words(peak) { name(words, in: peak.name, unit, context) }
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

    /// A pole on this place, with a swallow-tailed flag: filled, or only its outline.
    private func flag(at foot: CGPoint, tall: Double, colour: Color?, _ context: GraphicsContext) {
        let top = Double(foot.y) - tall, bottom = top + tall * 0.42
        let near = Double(foot.x) + 1, far = near + tall * 0.6, notch = near + tall * 0.44
        let corners = [CGPoint(x: near, y: top), CGPoint(x: far, y: top), CGPoint(x: notch, y: (top + bottom) / 2), CGPoint(x: far, y: bottom),
                       CGPoint(x: near, y: bottom)]
        let cloth = Path { path in
            path.addLines(corners)
            path.closeSubpath()
        }
        if let colour { context.fill(cloth, with: .color(colour)) }
        context.stroke(cloth, with: .color(Self.pole), lineWidth: 1.2)
        context.stroke(Path { $0.addLines([foot, CGPoint(x: foot.x, y: top - 1)]) }, with: .color(Self.pole), lineWidth: 2.4)
    }

    /// Both lines in the room kept for them. A long name is set smaller, and never runs out of it.
    private func name(_ words: (name: String, levels: String), in room: PageBox, _ unit: Double, _ context: GraphicsContext) {
        let middle = room.middle.x * unit
        let lines: [(String, [Double], Double)] = [(words.name, [40, 33, 27, 22], 0.24), (words.levels, [53, 40, 33], 0.76)]
        for (text, sizes, down) in lines {
            var drawn = Text(verbatim: text).font(IronroadStyle.gameFont(size: sizes[0] * unit))
            for size in sizes {
                drawn = Text(verbatim: text).font(IronroadStyle.gameFont(size: size * unit))
                if context.resolve(drawn).measure(in: CGSize(width: 1_000, height: 200)).width <= room.width * unit * 1.06 { break }
            }
            let level = (room.top + room.height * down) * unit
            let edge = context.resolve(drawn.foregroundStyle(Self.pole))
            for x in [-1.5, 0, 1.5] {
                for y in [-1.5, 0, 1.5] where x != 0 || y != 0 { context.draw(edge, at: CGPoint(x: middle + x, y: level + y)) }
            }
            context.draw(drawn.foregroundStyle(Self.cream), at: CGPoint(x: middle, y: level))
        }
    }
}

/// You, whoever you race, and the badge that says how far apart you are.
private struct InkedMapMarks: View, Animatable {
    let page: RunMap.Page
    let runners: MapRunners
    /// Metres along this lap.
    var you: Double
    var ghost: Double

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(you, ghost) }
        set { (you, ghost) = (newValue.first, newValue.second) }
    }

    private static let square = 18.0, coin = 17.0
    private static let rim = Color(hex: 0x33414E)

    var body: some View {
        Canvas { context, size in
            let layout = page.pictures.layout, unit = Double(size.width) / 1_000
            func spot(_ metres: Double) -> CGPoint {
                let point = layout.point(atMetres: metres)
                return CGPoint(x: point.x * unit, y: point.y * unit)
            }
            medals(size, context, spot)
            // On a new route nobody in front has a road to stand on. The badge still says how far off they are.
            if runners.ghost != nil, layout.isWhole || runners.gap >= 0 {
                let place = spot(ghost), circle = Path(ellipseIn: CGRect(x: place.x - 6, y: place.y - 6, width: 12, height: 12))
                context.fill(circle, with: .color(JourneyScene.ghostName))
                context.stroke(circle, with: .color(Self.rim), lineWidth: 2)
            }
            let here = spot(you), side = Self.square
            let box = CGRect(x: here.x - side / 2, y: here.y - side / 2, width: side, height: side)
            context.fill(Path(box), with: .color(IronroadStyle.background))
            context.fill(Path(box.insetBy(dx: 3, dy: 3)), with: .color(IronroadStyle.figure))
            badge(beside: here, size, unit, context)
        }
        .allowsHitTesting(false)
    }

    /// Each at its own place on the road. One that you would hide steps off it, up when it is in front.
    private func medals(_ size: CGSize, _ context: GraphicsContext, _ spot: (Double) -> CGPoint) {
        let isWhole = page.pictures.layout.isWhole, own = spot(you), side = Self.coin
        var taken: [CGRect] = []
        for coin in runners.medals.sorted(by: { abs($0.gap) < abs($1.gap) }) {
            let isAhead = coin.gap < 0, step = isAhead ? -1.0 : 1
            guard isWhole || !isAhead else { continue }
            let place = spot(page.progress(metres: coin.metres).marker)
            var box = CGRect(x: place.x - side / 2, y: place.y - side / 2, width: side, height: side)
            if abs(own.x - place.x) < 15, abs(own.y - place.y) < 15 { box.origin.y = own.y - side / 2 + step * 17 }
            while taken.contains(where: { $0.insetBy(dx: 2, dy: 2).intersects(box) }) { box.origin.y += step * side }
            taken.append(box)
            context.draw(Image(coin.medal.coin).interpolation(.none), in: box)
        }
    }

    private func badge(beside place: CGPoint, _ size: CGSize, _ unit: Double, _ context: GraphicsContext) {
        guard let name = runners.name else { return }
        let colour = runners.gap.rounded() < 0 ? IronroadStyle.lagging : IronroadStyle.progress
        let gap = IronroadStyle.numberText(RaceWords.gap(runners.gap), size: 20).foregroundStyle(colour)
        let words = context.resolve(Text("\(Text(verbatim: name).foregroundStyle(JourneyScene.ghostName)) \(gap)").font(IronroadStyle.gameFont(size: 20)))
        let room = words.measure(in: CGSize(width: size.width - 32, height: 60))
        let page = PageBox(left: 0, top: 0, right: size.width, bottom: size.height)
        let names = self.page.pictures.layout.country.peaks.map { peak in
            PageBox(left: peak.name.left * unit, top: peak.name.top * unit, right: peak.name.right * unit, bottom: peak.name.bottom * unit)
        }
        let box = MapMarks.badge(width: room.width + 16, height: room.height + 3, beside: PagePoint(x: place.x, y: place.y), reach: Self.square / 2,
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

/// The map in the road's place while a run goes, or is held.
struct TrainRunMap: View {
    let reading: RunReading
    let desk: RunDesk
    @State private var size = CGSize.zero
    @Environment(\.workoutInstant) private var still
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let run = reading.body, metres = run.metres ?? 0
        ZStack {
            IronroadStyle.background
            if let page = desk.map.page, page.runID == run.runID, !page.isOver {
                InkedMapView(page: page, activity: run.activity, metres: metres,
                             runners: MapRunners(run.race, raceSeconds: run.clock.raceSeconds(at: reading.now), metres: metres))
            }
        }
        .animation(still == nil ? .easeInOut(duration: 0.4) : nil, value: desk.map.page?.sheet(metres: metres))
        .overlay(alignment: .top) {
            // It comes out of the dark under the clock, as on the board.
            LinearGradient(colors: [IronroadStyle.background, IronroadStyle.background.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 40)
        }
        .onGeometryChange(for: CGSize.self, of: \.size) { size = $0 }
        .task(id: size) {
            while !Task.isCancelled {
                let began = ContinuousClock.now
                await desk.updateMap(at: still ?? .now, size: size, scale: displayScale)
                // A long new route takes longer, and is then drawn less often.
                do { try await Task.sleep(for: max(Duration.seconds(2), (ContinuousClock.now - began) * 4)) } catch { return }
            }
        }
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
                if let page { InkedMapView(page: page, activity: reading.body.activity, metres: reading.body.distance ?? 0, isOver: true) }
            }
            .animation(.easeInOut(duration: 0.4), value: page == nil)
            .onGeometryChange(for: CGSize.self, of: \.size) { size = $0 }
            .task(id: size) {
                guard size.width > 0 else { return }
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
