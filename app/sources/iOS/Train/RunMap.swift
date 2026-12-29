import Foundation
import IronroadCore
import Observation

/// Keeps up with a run's own route file, off the main thread, and says whether it goes the way of a known one.
actor RunRouteReader {
    struct Reading: Sendable {
        let fixes: [RouteFix]
        let origin: RoutePlace?
        /// Metres along the known route. Nil on a route of its own, and until the first 200 m have shown which it is.
        let along: Double?
    }

    private let file: URL
    private var isRead: UInt64 = 0
    /// The start of a line whose end is not written yet.
    private var rest = Data()
    private var origin: RoutePlace?
    private var fixes: [RouteFix] = []
    private var follower: RouteFollower?
    private var told = 0

    init(_ file: URL) { self.file = file }

    /// From the start again, by what the run has done so far.
    func follow(_ known: MapCourse?) { (follower, told) = (known.map(RouteFollower.init(known:)), 0) }

    func read() -> Reading {
        readOn()
        while told < fixes.count {
            _ = follower?.take(fixes[told])
            told += 1
        }
        var along: Double?
        if case .following(let metres)? = follower?.state { along = metres }
        return Reading(fixes: fixes, origin: origin, along: along)
    }

    /// Only what is new. Once the run is sent the file is gone, and what was read stays.
    private func readOn() {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: isRead)) != nil, let new = try? handle.readToEnd(), !new.isEmpty else { return }
        isRead += UInt64(new.count)
        rest.append(new)
        guard let end = rest.lastIndex(of: UInt8(ascii: "\n")) else { return }
        let lines = Data(rest[...end]).split(separator: UInt8(ascii: "\n"))
        rest = Data(rest[rest.index(after: end)...])
        for line in lines {
            if origin == nil {
                origin = try? JSONDecoder().decode(RoutePlace.self, from: line)
            } else if let fix = try? JSONDecoder().decode(RouteFix.self, from: line) {
                fixes.append(fix)
            }
        }
    }
}

/// The map of the run in hand: which road it is on, and the country laid round it. The land is laid once and kept, however often
/// the map is opened. Nothing here says how far anybody has run; it is told.
@MainActor @Observable
final class RunMap {
    struct Page {
        let runID: UUID
        let pictures: InkedMapPictures
        let course: MapCourse
        /// How far the run had gone when this was made.
        let metres: Double
        /// Metres along this road less the metres run. They differ on a road that is followed.
        let offset: Double
        let levels: MapLevels
        let isOver: Bool

        func progress(metres: Double) -> MapProgress { course.progress(metres: metres + offset) }

        /// Metres along this lap, of metres along the whole way.
        func marker(_ along: Double) -> Double { course.progress(metres: along).marker }

        /// In the page's own units.
        func point(_ along: Double) -> PagePoint { pictures.layout.point(atMetres: marker(along)) }

        /// Changes with the ground under it, and with every lap, when the ink begins again.
        func lapID(_ along: Double) -> String {
            let page = pictures.layout.page
            return "\(course.progress(metres: along).lap) \(course.isWhole) \(page.metresAcross) \(page.centre.east) \(page.centre.north)"
        }
    }

    /// What the land was laid for. With any of it changed, it is laid anew.
    private struct Ground: Equatable {
        let ground: MapCourse.Ground
        let known: String?
        let lap: Int
        let isOver: Bool
    }

    /// What the page was last brought up to. While you stand, there is nothing to do.
    private struct Asked: Equatable {
        let metres: Double
        let isOver: Bool
        let ghost: String?
        let size: CGSize
        let hasFigures: Bool
    }

    /// A new route takes a piece of land away now and then. The picture is made again no more often than this.
    static let leastBetween = 5.0
    /// A finished run shorter than this has no map worth drawing.
    static let shortest = 200.0

    private(set) var page: Page?
    /// Who stands on it, and where. It changes every other second, in a few steps, and not at all while nobody moves.
    private(set) var shown: MapRunners?
    @ObservationIgnored private let routes: any SavedRouteReading
    @ObservationIgnored private let painter: InkedMapPainter
    @ObservationIgnored private var runID: UUID?
    @ObservationIgnored private var route: RunRouteReader?
    @ObservationIgnored private var known: (id: String, course: MapCourse?)?
    @ObservationIgnored private var ground: Ground?
    @ObservationIgnored private var asked: Asked?
    @ObservationIgnored private var mountains: [LevelMountain] = []
    @ObservationIgnored private var paintedAt = Date.distantPast
    @ObservationIgnored private var isBusy = false

    init(routes: any SavedRouteReading = HealthRouteReader(), painter: InkedMapPainter = .shared) {
        self.routes = routes
        self.painter = painter
    }

    /// Brings the map up to the run. `ghostRun` is the past run that is raced, whose road may be this one.
    func update(_ body: RunBody, at now: Date, routeFile: URL?, ghostRun: RunHistoryItem?, size: CGSize, scale: CGFloat) async {
        guard !isBusy, let metres = body.distance, size.width > 0, size.height > 0 else { return }
        isBusy = true
        defer { isBusy = false }
        if runID != body.runID {
            (page, shown, route, known, ground, mountains) = (nil, nil, nil, nil, nil, [])
            (runID, asked, paintedAt) = (body.runID, nil, .distantPast)
        }
        let isOver = body.finishPressedAt != nil
        let asks = Asked(metres: metres, isOver: isOver, ghost: ghostRun?.id, size: size, hasFigures: body.figures != nil)
        guard asks != asked else { return }
        if route == nil { route = routeFile.map(RunRouteReader.init) }
        var read = await route?.read()
        if let ghostRun, known?.id != ghostRun.id, let origin = read?.origin {
            known = (ghostRun.id, await course(of: ghostRun, from: origin))
            await route?.follow(known?.course)
            read = await route?.read()
        }

        let fixes = read?.fixes ?? [], activity = body.activity
        let course: MapCourse, offset: Double
        if let known = known?.course, let along = read?.along {
            (course, offset) = (known, along - metres)
        } else if !fixes.isEmpty {
            let own = await Task.detached(priority: .utility) {
                MapCourse.route(fixes, runMetres: metres, activity: activity, isWhole: isOver)
            }.value
            guard let own else { return }
            (course, offset) = (own, 0)
        } else {
            // Nobody knows where it goes, so it goes round the painted country.
            let lap = MapLap.metres(activity: activity, planned: body.plannedMetres), repeats = body.plannedMetres == nil
            course = body.ground == .river ? .water(lapMetres: lap, repeats: repeats) : .paintedRoad(lapMetres: lap, repeats: repeats)
            offset = 0
        }
        if await lay(course, offset: offset, body, metres: metres, at: now, size: size, scale: scale) { asked = asks }
    }

    /// Brings everybody to where they are now, in about a second. Each step is a picture to draw, so there is one for every point
    /// they go, eight at most: at a run's own pace there is one or two, and the screen is still until the next time.
    func show(_ body: RunBody, at now: Date, width: CGFloat, isStill: Bool) async {
        guard let page, page.runID == body.runID else { return }
        let next = MapRunners(body, at: now, offset: page.offset)
        guard next != shown else { return }
        if !isStill, let from = shown {
            let steps = Self.steps(from, next, on: page, width: width)
            for step in 1..<steps {
                shown = from.towards(next, Double(step) / Double(steps))
                do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
            }
        }
        shown = next
    }

    static func steps(_ from: MapRunners, _ next: MapRunners, on page: Page, width: CGFloat) -> Int {
        var far = page.point(from.you).distance(to: page.point(next.you))
        if let old = from.ghost, let new = next.ghost { far = max(far, page.point(old).distance(to: page.point(new))) }
        let points = far * Double(width) / 1_000
        return points.isFinite ? Int(min(8, max(1, points.rounded(.up)))) : 1
    }

    private func course(of run: RunHistoryItem, from origin: RoutePlace) async -> MapCourse? {
        guard let fixes = await routes.route(of: run, from: origin) else { return nil }
        // How fast a kind of workout can go only matters for a ride, and a ride's route has been through that once.
        return MapCourse.route(fixes, runMetres: run.distanceMetres, activity: .cycling, isWhole: true)
    }

    /// False when it is to be tried again.
    private func lay(_ course: MapCourse, offset: Double, _ body: RunBody, metres: Double, at now: Date, size: CGSize, scale: CGFloat) async -> Bool {
        let isOver = body.finishPressedAt != nil, isKnown = course.ground == .route && known?.course == course, last = page
        var offset = offset
        // GPS wanders a few metres back along a known road, and the ink never does.
        if isKnown, let last, last.course == course { offset = max(offset, last.metres + last.offset - metres) }
        let lap = course.progress(metres: metres + offset).lap
        let wanted = Ground(ground: course.ground, known: isKnown ? known?.id : nil, lap: lap, isOver: isOver)
        let isSameGround = wanted == ground
        let from = course.repeats ? Double(lap - 1) * course.lapMetres : 0, to = course.repeats ? from + course.lapMetres : max(course.lapMetres, metres)
        let levels = MapLevels.read(body, from: from, to: to, at: now)
        // Once laid a mountain stays, whatever is foretold later. A level that nobody foresaw may still find room for one.
        let laid = isSameGround ? mountains : []
        let all = laid + levels.mountains.filter { new in !laid.contains { $0.skill == new.skill } }
        let peaks = all.map { MapPeak(id: $0.peak.id, atMetres: $0.peak.atMetres + offset, tall: $0.peak.tall, nameWidth: $0.peak.nameWidth) }

        let previous = isSameGround ? last?.pictures.layout : nil
        let height = 1_000 * Double(size.height) / Double(size.width), seed = Self.seed(isKnown ? known?.id ?? "" : body.runID.uuidString)
        // A medal comes to rest on the finish's map, whose levels then stand clear of it.
        let rest = MedalClimbPlace.rest(in: size, displayScale: scale), unit = 1_000 / Double(size.width)
        let written = isOver ? PageBox(left: 0, top: Double(rest.minY) * unit, right: Double(rest.maxX) * unit, bottom: height) : nil
        let layout = await Task.detached(priority: .utility) {
            InkedMapLayout.make(course: course, height: height, peaks: peaks, written: written, seed: seed, previous: previous)
        }.value
        let isNew = last.map { !$0.pictures.layout.looksTheSame(as: layout) } ?? true
        if isNew, isSameGround, !course.isWhole, abs(now.timeIntervalSince(paintedAt)) < Self.leastBetween { return false }
        guard let pictures = try? await painter.pictures(for: layout, size: size, scale: scale), runID == body.runID else { return false }
        if isNew { paintedAt = now }
        (ground, mountains) = (wanted, all)
        let made = Page(runID: body.runID, pictures: pictures, course: course, metres: metres, offset: offset,
                        levels: MapLevels(now: levels.now, mountains: all), isOver: isOver)
        // On another ground, or on the next lap, nobody walks there from where they stood on the last one.
        let there = made.lapID(metres + offset)
        if shown.map({ last?.lapID($0.you) != there || made.lapID($0.you) != there }) ?? true {
            shown = MapRunners(body, at: now, offset: offset)
        }
        page = made
        return true
    }

    /// The same run always gets the same country. Swift's own hashes change with every launch, so this one is written out.
    nonisolated static func seed(_ name: String) -> UInt64 {
        name.lowercased().utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x0000_0100_0000_01B3 }
    }
}
