import Foundation
import IronroadCore
import SwiftUI
import Testing

@testable import Ironroad

/// What the Watch lends a workout on the iPhone and the iPad, on a scripted
/// link. The end of rest is `RestEndAnnouncerTests`', the link `PhoneBesideLinkTests`'.
@Suite("The Watch beside a workout's page", .serialized)
@MainActor
struct PhoneBesideScreensTests {
    private static let six = PanelBench.six

    /// Four sets in hand and the first not begun, with the Watch's part switched on.
    private func open(_ link: ScriptedBesideLink) throws -> (PanelBench, PanelBench.App, WatchBeside) {
        let bench = try PanelBench()
        bench.defaults.set(try JSONEncoder().encode(TrainParts([.lift, .watch])), forKey: "ironroad.train.parts.one")
        try bench.plant()
        let app = bench.open(link: link)
        return (bench, app, try #require(app.beside))
    }

    @Test("The Watch is asked once and by a player who is looking, told of each set, and let go. Nothing waits for it")
    func askedAndLetGo() async throws {
        let link = ScriptedBesideLink(), (bench, app, _) = try open(link)
        link.hangs = true
        defer { link.hangs = false }
        bench.mayCall = true
        await bench.rest()
        #expect(link.asked.isEmpty)
        app.store.isAway = false
        await bench.until { !link.asked.isEmpty }
        app.store.log(.repetitions(8))
        #expect(app.store.workout?.setsDone == 1)
        await bench.until { link.sent.last?.rest != nil }
        #expect(link.asked.count == 1 && link.sent.last?.rest?.endsAt == bench.now + 150)
        app.store.discard()
        #expect(app.store.workout == nil)
        await bench.until { !link.ended.isEmpty }
        #expect(link.ended.map(\.ended) == [true])
    }

    @Test("At rest the heart is green once it is where the last set began, and one more beat is not", arguments: [(120.0, true), (121, false)])
    func green(beats: Double, isBack: Bool) async throws {
        let link = ScriptedBesideLink(.helping), (bench, app, beside) = try open(link)
        link.say(120, at: bench.now)
        await bench.rest()
        bench.now += 40
        link.say(151, at: bench.now)
        await bench.rest()
        app.store.log(.repetitions(8))
        #expect(beside.chip(at: bench.now) == .beats(151, isBack: false))
        bench.now += 60
        link.say(beats, at: bench.now)
        #expect(beside.chip(at: bench.now) == .beats(Int(beats), isBack: isBack))
        // Ten seconds after it was taken it is nobody's heart now.
        #expect(beside.chip(at: bench.now + 10) != nil && beside.chip(at: bench.now + 10.1) == nil)
    }

    @Test("A Watch that goes, or never answers, is said once for some seconds. Working, or asked again, it says nothing")
    func lost() async throws {
        let link = ScriptedBesideLink(), (bench, app, beside) = try open(link)
        var wake: [CheckedContinuation<Void, any Error>] = []
        beside.sleep = { _ in try await withCheckedThrowingContinuation { wake.append($0) } }
        link.answer = .asking
        app.store.isAway = false
        await bench.until { link.state == .asking }
        #expect(beside.chip(at: bench.now) == nil)
        link.state = .none
        await bench.until { !wake.isEmpty }
        // It may be back at once, so nothing is said yet.
        #expect(!beside.isGone)
        wake.removeFirst().resume()
        await bench.until { beside.isGone && !wake.isEmpty }
        #expect(beside.chip(at: bench.now) == .gone)
        wake.removeFirst().resume()
        await bench.until { !beside.isGone }
        #expect(beside.chip(at: bench.now) == nil)

        link.state = .helping
        await bench.rest()
        #expect(!beside.isGone && beside.chip(at: bench.now) == nil)
        link.state = .lost
        await bench.until { !wake.isEmpty }
        let asked = link.asked.count
        beside.askAgain()
        await bench.until { link.state == .asking }
        #expect(link.asked.count == asked + 1 && beside.chip(at: bench.now) == nil)
        wake.forEach { $0.resume() }
    }

    @Test("In a run the Watch's heart wins while it is fresh, and a strap's is heard once it is not")
    func watchFirst() async throws {
        @MainActor final class Strap: HeartRateSource {
            let (stream, voice) = AsyncStream.makeStream(of: HeartRateReading.self)
            func readings() -> AsyncStream<HeartRateReading> { stream }
        }
        @MainActor final class Heard { var beats: [Double] = [], now = PhoneBesideScreensTests.six }
        let strap = Strap(), heard = Heard(), link = ScriptedBesideLink(.helping)
        let heart = WatchFirstHeart(strap: strap, now: { heard.now })
        heart.join(link)
        let readings = heart.readings()
        let listening = Task { for await reading in readings { heard.beats.append(reading.beats) } }
        defer { listening.cancel() }
        func settle() async { try? await Task.sleep(for: .milliseconds(40)) }

        link.say(140, at: heard.now)
        await settle()
        strap.voice.yield(.init(beats: 90, at: heard.now))
        await settle()
        heard.now += 11
        strap.voice.yield(.init(beats: 91, at: heard.now))
        await settle()
        link.say(143, at: heard.now)
        await settle()
        #expect(heard.beats == [140, 91, 143])
    }

    // MARK: - Its place on the pages

    private func picture(_ page: some View, _ size: CGSize, _ beside: WatchBeside?) throws -> Data {
        let renderer = ImageRenderer(content: page.frame(width: size.width, height: size.height).background(.black)
            .environment(\.workoutInstant, TrainFixture.instant).environment(\.workoutMoment, 0).environment(\.watchBeside, beside))
        return try #require(renderer.uiImage?.pngData())
    }

    private func opened(_ workout: LiveWorkout) -> LiveWorkoutStore {
        let name = "beside-\(UUID().uuidString)", files = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let store = LiveWorkoutStore(.init(client: { nil }, scope: { "one" }, energy: { nil }, now: { TrainFixture.instant }, isReady: true, canLog: true,
                                           defaults: UserDefaults(suiteName: name)!, files: LiveWorkoutFiles(directory: files)))
        store.adopt(home: TrainFixture.home, routine: nil, workout: workout, problem: nil)
        return store
    }

    /// One that helps and has not been heard for longer than ten seconds.
    private func silent(_ store: LiveWorkoutStore) -> WatchBeside {
        let link = ScriptedBesideLink(.helping)
        link.say(142, at: TrainFixture.instant - 11)
        return WatchBeside(store: store, host: BesideHost(WorkoutInHand(store: store, run: nil), link: link))
    }

    @Test("Without a reading each page is as it is without a Watch, to the pixel. With one the heart is on it", arguments: [
        (TrainFixture.Board.setsHeart, CGSize(width: 370, height: 90)), (.restMid, CGSize(width: 402, height: 874)),
        (.padRestStart, CGSize(width: 1_194, height: 834)), (.padRestTall, CGSize(width: 834, height: 1_194)), (.padRestNarrow, CGSize(width: 507, height: 834)),
    ])
    func placeOnThePage(board: TrainFixture.Board, size: CGSize) throws {
        let workout = try #require(TrainBoards.scene(for: board)?.workout), store = opened(workout), place = TrainPlace()
        func page(_ beside: WatchBeside?) throws -> Data {
            guard board != .setsHeart, let rest = workout.rest else {
                return try picture(WorkoutTotals(workout: workout, road: store.road, hit: nil, hasLanded: true, sizes: .phone), size, beside)
            }
            guard board == .restMid else { return try picture(PadTrainRest(store: store, place: place, workout: workout, rest: rest), size, beside) }
            return try picture(RestRoadScreen(store: store, place: place, workout: workout, rest: rest, insets: EdgeInsets()) { EmptyView() }, size, beside)
        }
        let plain = try page(nil)
        #expect(try page(silent(store)) == plain)
        #expect(try page(board.watchBeside(store)) != plain)
    }
}
