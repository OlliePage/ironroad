import CoreText
import Foundation
import IronroadCore
import Testing
import UIKit

@testable import Ironroad

/// A routine changed on its page: on this device before it is on screen, then
/// on the server by itself. No screen is involved.
@Suite("Routine store")
@MainActor
struct RoutineStoreTests {
    nonisolated private static let six = Date(timeIntervalSince1970: 1_798_394_400)

    /// One player's device, and a server that keeps what it is sent.
    @MainActor private final class Device {
        enum Server { case answers, noSignal, conflict(RoutineDocument), gone, refuses }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("routine-\(UUID().uuidString)", isDirectory: true)
        let defaults = UserDefaults(suiteName: "routine-\(UUID().uuidString)")!
        var scope = "one", now = six, server = Server.answers
        /// Whether the server does the next thing it is asked and the reply is lost.
        var losesReply = false
        /// Hevy's newer version, while it waits for the player's answer.
        private(set) var isWaiting = true, tookHevys = false
        private(set) var sent: [RoutineSaveRequest] = [], asked: [String] = [], planned: [XPForecastPlanCreateRequest] = []

        func store() -> LiveWorkoutStore {
            LiveWorkoutStore(.init(client: { self.client }, scope: { self.scope }, energy: { nil }, now: { self.now }, isReady: true,
                                   canLog: true, defaults: defaults, files: LiveWorkoutFiles(directory: folder)))
        }

        /// The week's own store, on the same server.
        func week() -> XPForecastPhoneStore {
            let client = client
            let week = XPForecastPhoneStore(timeZone: TimeZone(identifier: "Europe/London")!, defaults: defaults, now: { six }, makeClient: { _ in client })
            week.configure(.init(baseURL: URL(string: "https://example.invalid")!, readKey: "read", writeKey: "write", scope: scope))
            return week
        }

        var client: SkillsAPIClient {
            SkillsAPIClient(baseURL: URL(string: "https://example.invalid")!, readKey: "read", appWriteKey: "write", transport: { request in
                try await MainActor.run { try self.respond(to: request) }
            })
        }

        private func respond(to request: URLRequest) throws -> (Data, URLResponse) {
            let url = request.url!, method = request.httpMethod ?? "GET"
            asked.append("\(method) \(url.path)")
            func answer(_ status: Int, _ body: Data = Data()) -> (Data, URLResponse) {
                (body, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
            }
            if case .noSignal = server { throw URLError(.notConnectedToInternet) }
            if url.path == "/forecast/plans", method == "POST" {
                let plan = try APIJSONCoding.decode(XPForecastPlanCreateRequest.self, from: request.httpBody ?? Data())
                planned.append(plan)
                return answer(201, try APIJSONCoding.encode(XPForecastPlanPayload(
                    id: "plan-\(planned.count)", routineID: plan.routineID ?? "past", routineTitle: "Push A", folderTitle: nil, sourceRevision: nil,
                    plannedAt: plan.plannedAt, timeZone: plan.timeZone, day: "2026-12-27", overrides: [], source: .current, createdAt: six, updatedAt: six)))
            }
            if url.lastPathComponent == "hevy" {
                let missing = Data(#"{"error":{"code":"routine_not_found","message":"No."}}"#.utf8)
                if method == "GET" {
                    return isWaiting ? answer(200, try APIJSONCoding.encode(HevyVersionPayload(revision: "two", start: hevys))) : answer(404, missing)
                }
                let takes = try APIJSONCoding.decode(HevyVersionAnswer.self, from: request.httpBody ?? Data()).takes
                if isWaiting { (isWaiting, tookHevys) = (false, takes) }
                if losesReply {
                    losesReply = false
                    throw URLError(.networkConnectionLost)
                }
                return takes == tookHevys ? answer(204) : answer(409, Data(#"{"error":{"code":"routine_changed","message":"No."}}"#.utf8))
            }
            if method == "GET", tookHevys, url.path != "/train" { return answer(200, try APIJSONCoding.encode(hevys)) }
            if method == "GET" {
                return answer(200, url.path == "/train" ? try APIJSONCoding.encode(home) : try APIJSONCoding.encode(start))
            }
            switch server {
            case .conflict(let newest):
                return answer(409, try APIJSONCoding.encode(RoutineChangedPayload(error: .init(code: RoutineChangedPayload.code, message: "No."), routine: newest)))
            case .gone: return answer(404, Data(#"{"error":{"code":"routine_not_found","message":"No."}}"#.utf8))
            case .refuses: return answer(400, Data(#"{"error":{"code":"routine_invalid","message":"No."}}"#.utf8))
            case .answers, .noSignal: break
            }
            if method == "DELETE" { return answer(204) }
            if url.lastPathComponent == "restore" {
                return answer(200, try APIJSONCoding.encode(RoutinePayload(routine: sent.last!.routine)))
            }
            let request = try APIJSONCoding.decode(RoutineSaveRequest.self, from: request.httpBody ?? Data())
            sent.append(request)
            var routine = request.routine
            routine.revision = request.baseRevision + 1
            return answer(200, try APIJSONCoding.encode(RoutinePayload(routine: routine)))
        }
    }

    nonisolated private static let home = TrainHomePayload(schemaVersion: 1, parts: .init([.lift]), suggested: nil, routines: [
        .init(routineID: "push-a", title: "Push A", folderTitle: nil, source: "hevy", exerciseCount: 2, setCount: 4, minutes: 40,
              lastXP: nil, lastDoneAt: nil, skills: ["chest"], templateIDs: ["press", "fly"], inReach: []),
    ])

    /// The same routine as Hevy has it now.
    nonisolated private static let hevys = TrainStartPayload(
        schemaVersion: 1, routineID: "push-a", title: "Push B", exercises: start.exercises, figures: start.figures, lastXP: nil)

    nonisolated private static let start: TrainStartPayload = {
        let set = LoggedSet(kind: "normal", weightKilograms: 80, repetitions: 8)
        func exercise(_ id: String, _ count: Int) -> TrainStartPayload.Exercise {
            .init(templateID: id, title: id, notes: nil, supersetID: nil, restSeconds: 90, targets: Array(repeating: set, count: count))
        }
        return TrainStartPayload(
            schemaVersion: 1, routineID: "push-a", title: "Push A", exercises: [exercise("press", 3), exercise("fly", 1)],
            figures: .init(player: TrainPlayerFigures(
                schemaVersion: 1, scoringVersion: 9, instant: six, bodyMassKilograms: 80, energyMultiplier: 1, trainingMultiplier: nil,
                comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: []), exercises: ["press", "fly"].map {
                    TrainExerciseFigures(templateID: $0, title: $0, entryKind: .weighted, needsWeight: true, shares: [.init(skill: "chest", share: 1)],
                                         rollingBest: .init(exerciseID: $0, peak: 100, referenceValue: 100, lastObservation: six.addingTimeInterval(-86_400)),
                                         lastSets: Array(repeating: set, count: 3))
                }), lastXP: 4_000)
    }()

    private func opened(_ device: Device) async throws -> (LiveWorkoutStore, RoutineDocument) {
        let store = device.store()
        await store.refreshHome()
        store.openRoutine("push-a")
        await store.read(routineID: "push-a")
        return (store, try #require(store.routines.page?.document))
    }

    @Test("The first change to one from Hevy makes the player's own, and Hevy's is never written to")
    func ownVersion() async throws {
        let device = Device(), (store, before) = try await opened(device), press = before.exercises[0], total = try #require(store.routines.page).plan.total
        store.routines.change(.weight(90), set: press.sets[0].id, of: press.id)
        let page = try #require(store.routines.page), own = page.document
        #expect(own.isOwn && own.sourceRoutineID == "push-a" && own.title == "Push A" && !page.isHevys)
        #expect(own.exercises[0].sets.map(\.set.weightKilograms) == [90, 90, 90], "the sets after it that matched go with it")
        #expect(page.plan.total > total)
        #expect(store.routines.notice?.kind == .ownVersion)
        // In the list at once, in the place of the one it was made from.
        #expect(store.home?.routines.map(\.routineID) == [own.id] && store.home?.routines.first?.source == "ironroad")
        await store.routines.send()
        #expect(device.sent.map(\.routine.id) == [own.id] && device.sent.map(\.baseRevision) == [0])
        #expect(!device.asked.contains { !$0.hasPrefix("GET") && $0.contains("push-a") })
        // The next change goes from the revision the server now has.
        store.routines.moveRest(of: press.id, by: 15)
        await store.routines.send()
        #expect(device.sent.last?.baseRevision == 1 && device.sent.last?.routine.exercises[0].restSeconds == 105)
    }

    @Test("One from Hevy keeps its badge once it is changed, and a ready-made one never has it")
    func badge() {
        for (id, isFromHevy) in [("push-a", true), (StarterRoutines.all[0].id, false)] {
            let store = Device().store(), routines = store.routines
            routines.open(id)
            routines.show(TrainStartPayload(schemaVersion: 1, routineID: id, title: "Push", exercises: Self.start.exercises,
                                            figures: Self.start.figures, lastXP: nil), for: id)
            #expect(routines.page?.isFromHevy == isFromHevy)
            routines.rename("Mine")
            #expect(routines.page?.document.isOwn == true && routines.page?.isFromHevy == isFromHevy)
        }
    }

    @Test("A change with no signal outlives the app, is what START begins, and goes when the signal is back")
    func noSignal() async throws {
        let device = Device(), (store, before) = try await opened(device), fly = before.exercises[1]
        device.server = .noSignal
        store.routines.remove(exercise: fly.id)
        store.routines.rename("Mine")
        await store.routines.send()
        #expect(store.routines.notice?.kind == .notSavedYet && device.sent.isEmpty)

        let again = device.store()
        try await again.start(routineID: "push-a")
        #expect(again.workout?.title == "Mine" && again.workout?.blocks.map(\.templateID) == ["press"])
        device.server = .answers
        device.now += 60
        await again.routines.send()
        #expect(device.sent.last?.routine.title == "Mine" && device.sent.last?.routine.exercises.count == 1)
        // Nothing waits any more, in this app or the next.
        await device.store().routines.send()
        #expect(device.sent.count == 1)
    }

    @Test("An exercise taken out can be put back as it was")
    func undoExercise() async throws {
        let device = Device(), (store, before) = try await opened(device)
        store.routines.remove(exercise: before.exercises[0].id)
        #expect(store.routines.page?.document.exercises.map(\.templateID) == ["fly"] && store.routines.notice?.canUndo == true)
        await store.routines.undo()
        #expect(store.routines.page?.document.exercises == before.exercises && store.routines.notice == nil)
        // Its last set takes the exercise with it, and that can be put back too.
        let fly = before.exercises[1]
        store.routines.removeSet(fly.sets[0].id, of: fly.id)
        #expect(store.routines.page?.document.exercises.count == 1 && store.routines.notice?.kind == .exerciseRemoved)
    }

    @Test("Deleted only once the server has said so, and Undo brings it back")
    func delete() async throws {
        let device = Device(), (store, before) = try await opened(device)
        store.routines.moveRest(of: before.exercises[0].id, by: 15)
        await store.routines.send()
        let id = try #require(store.routines.page?.document.id)
        device.server = .noSignal
        #expect(await store.routines.delete() == false)
        #expect(store.routines.page != nil && store.routines.notice?.kind == .notDeleted)
        device.server = .answers
        #expect(await store.routines.delete())
        #expect(store.routines.page == nil && store.routines.notice?.kind == .routineDeleted)
        await store.routines.undo()
        #expect(device.asked.suffix(3).contains("POST /train/routines/\(id)/restore") && store.routines.notice == nil)
    }

    /// The player's own version of Push A, on the server and on the page, and Hevy's newer one read.
    private func looking(_ device: Device) async throws -> (LiveWorkoutStore, own: RoutineDocument, HevyVersionPayload) {
        let (store, before) = try await opened(device)
        store.routines.change(.weight(90), set: before.exercises[0].sets[0].id, of: before.exercises[0].id)
        await store.routines.send()
        return (store, try #require(store.routines.page?.document), try #require(await store.routines.readHevysVersion()))
    }

    @Test("Hevy's version taken on another device is on the page, so the next change is not lost, and Undo is offered")
    func takenElsewhere() async throws {
        let device = Device(), (store, own, _) = try await looking(device), other = device.client
        try await other.answerHevy(id: own.id, takes: true, revision: "two")
        #expect(await store.routines.readHevysVersion() == nil)
        #expect(store.routines.page?.document.id == "push-a" && store.routines.page?.document.title == "Push B")
        #expect(store.routines.notice?.kind == .hevysNow && store.routines.notice?.canUndo == true)
        // The next change is a new version of the player's own.
        let press = try #require(store.routines.page?.document.exercises.first)
        store.routines.change(.weight(95), set: press.sets[0].id, of: press.id)
        await store.routines.send()
        let sent = try #require(device.sent.last)
        #expect(sent.routine.id != own.id && sent.routine.sourceRoutineID == "push-a" && sent.baseRevision == 0)
    }

    @Test("Hevy's version taken with the reply lost: the page stays, and the same answer again takes it")
    func takenWithTheReplyLost() async throws {
        let device = Device(), (store, own, version) = try await looking(device)
        device.losesReply = true
        #expect(await store.routines.answerHevy(takes: true, version: version) == .notDone)
        #expect(store.routines.page?.document.id == own.id && store.routines.notice?.kind == .notChanged)
        #expect(await store.routines.answerHevy(takes: true, version: version) == .done)
        #expect(store.routines.page?.document.title == "Push B" && store.routines.notice?.kind == .hevysNow)
        await store.routines.undo()
        #expect(store.routines.page?.document.id == own.id)
    }

    @Test("Changed on another device since: the newest copy is on the page, and nothing is sent over it")
    func conflict() async throws {
        let device = Device(), (store, before) = try await opened(device)
        var newest = before.ownVersion(at: Self.six)
        store.routines.moveRest(of: before.exercises[0].id, by: 15)
        let own = try #require(store.routines.page?.document)
        newest = RoutineDocument(id: own.id, sourceRoutineID: "push-a", title: "From the iPad", revision: 7, createdAt: Self.six,
                                 exercises: newest.exercises)
        device.server = .conflict(newest)
        await store.routines.send()
        #expect(store.routines.page?.document.title == "From the iPad" && store.routines.notice?.kind == .changedElsewhere)
        device.server = .answers
        store.routines.moveRest(of: newest.exercises[0].id, by: 15)
        await store.routines.send()
        #expect(device.sent.last?.baseRevision == 7)
    }

    @Test("Another player on this device neither sees nor sends the first one's change")
    func anotherPlayer() async throws {
        let device = Device(), (store, before) = try await opened(device)
        device.server = .noSignal
        store.routines.rename("Mine")
        #expect(before.title == "Push A")
        await store.routines.send()
        device.scope = "two"
        device.server = .answers
        let second = device.store()
        await second.refreshHome()
        await second.routines.send()
        #expect(device.sent.isEmpty && second.home?.routines.first?.title == "Push A")
    }

    nonisolated private static func listing(_ id: String, _ skill: Skill, last: [LoggedSet] = []) -> TrainExerciseListing {
        TrainExerciseListing(id: id, title: id, entryKind: .weighted, mainSkills: [skill], last: last.isEmpty ? nil : .init(at: six, sets: last))
    }

    @Test("A new routine is kept once it has an exercise, and is named by what is in it until it has a name")
    func newRoutine() async throws {
        let device = Device(), store = device.store()
        await store.read(routineID: "push-a")
        #expect(await store.newRoutine())
        await store.routines.send()
        #expect(store.routines.page?.document.exercises.isEmpty == true && device.sent.isEmpty)
        device.server = .noSignal
        let last = LoggedSet(kind: "normal", weightKilograms: 60, repetitions: 10)
        store.routines.add([Self.listing("row", .back, last: [last, last]), Self.listing("curl", .biceps)])
        let page = try #require(store.routines.page), made = page.document
        #expect(made.isOwn && made.title == "\(Skill.back.displayName) and \(Skill.biceps.displayName)")
        #expect(made.exercises.map(\.templateID) == ["row", "curl"] && made.exercises[0].sets.map(\.set) == [last, last])
        // What they pay is not known, and is never shown as nothing.
        #expect(page.unpriced == ["row", "curl"] && page.plan.isPartial && page.plan.xp(exercise: made.exercises[0].id) == nil)
        device.server = .answers
        store.routines.rename("Mine")
        store.routines.remove(exercise: made.exercises[1].id)
        await store.routines.send()
        #expect(device.sent.last?.routine.title == "Mine" && device.sent.last?.baseRevision == 0)
    }

    @Test("Add on a page opened from the week: the routine goes in as it is now, with what is ticked, and one press is at the week")
    func addedFromItsPage() async throws {
        let device = Device(), store = device.store(), week = device.week(), plan = PlanPlace(), place = TrainPlace()
        await store.refreshHome()
        plan.open(on: Self.six)
        plan.pick(for: Self.six, in: week)
        week.ticked = [.routine("push-a"), .routine("legs")]
        place.planningDay = Self.six
        place.openRoutine("push-a", store)
        await store.read(routineID: "push-a")
        let press = try #require(store.routines.page?.document.exercises.first)
        store.routines.change(.weight(90), set: press.sets[0].id, of: press.id)
        let own = try #require(store.routines.page?.document.id)
        #expect(own != "push-a" && place.button(store, week, plan).title == "Add 2 to Sunday")
        await place.addToWeek(store, week, plan)
        // The server has the change before it is asked to plan it.
        let changes = device.asked.filter { !$0.hasPrefix("GET") }
        #expect(changes.count == 3 && changes.first?.contains(own) == true)
        #expect(Set(device.planned.map(\.routineID)) == [own, "legs"])
        #expect(!place.isPageOpen && plan.pickerDay == nil && !week.hasPicked && week.actionMessage == nil)

        // A past workout's page goes the same way.
        plan.pick(for: Self.six, in: week)
        place.planningDay = Self.six
        place.pastPage = .init(start: .pastSession("swim"), title: "Swimming")
        #expect(place.button(store, week, plan).title == "Add to Sunday")
        await place.addToWeek(store, week, plan)
        #expect(device.planned.last?.pastSessionID == "swim" && !place.isPageOpen && plan.pickerDay == nil)
    }

    @Test("Another exercise takes the place and the rest of the one it is changed for")
    func swap() async throws {
        let device = Device(), (store, before) = try await opened(device), press = before.exercises[0]
        store.routines.moveRest(of: press.id, by: 60)
        let new = try #require(store.routines.swap(exercise: press.id, for: Self.listing("dip", .chest)))
        let exercises = try #require(store.routines.page?.document.exercises)
        #expect(exercises.map(\.templateID) == ["dip", "fly"] && exercises[0].id == new && exercises[0].restSeconds == 150)
    }

    @Test("In a routine an exercise is there or not, whatever has been logged of it")
    func alreadyHere() async throws {
        let device = Device(), (store, before) = try await opened(device), workout = try #require(store.routines.page).plan.workout
        let all = [Self.listing("press", .chest), Self.listing("fly", .chest), Self.listing("dip", .chest)]
        for choice in [ExerciseListPresentation.Choice.add, .swap(before.exercises[0].id)] {
            let list = ExerciseListPresentation(choice: choice, workout: workout, exercises: all, isRoutine: true)
            #expect(list.state(all[1]) == .alreadyHere && list.line(all[1]) == "In this routine" && list.state(all[2]) == .open)
        }
    }

    @Test("A card held by its grip changes places once it is past a neighbour's middle")
    func drag() {
        let heights: [CGFloat] = [74, 74, 100]
        #expect(RoutineDrag.target(from: 0, offset: 40, heights: heights, gap: 8) == 0)
        #expect(RoutineDrag.target(from: 0, offset: 42, heights: heights, gap: 8) == 1)
        #expect(RoutineDrag.target(from: 0, offset: 500, heights: heights, gap: 8) == 2)
        #expect(RoutineDrag.target(from: 2, offset: -130, heights: heights, gap: 8) == 0)
        #expect((0..<3).map { RoutineDrag.shift(of: $0, from: 0, to: 1, by: 82) } == [0, -82, 0])
    }

    @Test("A name of sixty letters is whole on two lines between the way back and the pencil", arguments: [
        "Upper Body Strength and Conditioning, Winter Block Week Thre", "Glutes, Hamstrings and Lower Back Strengthening Programme B1",
        "Shoulders, Arms and a Bit of Core before the Long Weekend", "Shoulders, Arms and a Bit of Core",
    ])
    func longName(_ name: String) throws {
        let face = try #require(IronroadStyle.runeScapeFontName)
        let font = try #require(UIFont(name: face, size: RoutineName.fitted(name, size: 36, isPad: false)))
        // An iPhone's 402 points, less its margins, the two buttons and the gaps beside them.
        let room = CGRect(x: 0, y: 0, width: 402 - 32 - 36 - 36 - 16, height: 400)
        let words = NSAttributedString(string: name, attributes: [.font: font])
        let frame = CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(words), CFRange(location: 0, length: 0), CGPath(rect: room, transform: nil), nil)
        #expect((1...2).contains(CFArrayGetCount(CTFrameGetLines(frame))))
    }
}
