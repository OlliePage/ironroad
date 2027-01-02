import Foundation
@testable import Ironroad
import IronroadCore
import SwiftUI
import Testing

/// The real shell and TRAIN page in a window, with a workout going.
@Suite("Train in the shell", .serialized)
@MainActor
struct TrainShellTests {
    struct Shell {
        let host: WorkoutViewHost
        let place: ShellPlace
        let store: LiveWorkoutStore
        let inbox: PhoneOutcomeInbox
    }

    private static func settings() -> ConnectionSettings {
        let settings = ConnectionSettings(defaults: UserDefaults(suiteName: "train-shell-\(UUID().uuidString)")!,
                                          activatesConnectivity: false, loadsStoredValues: false, bundledCredentials: { _ in nil })
        settings.serverURLString = "https://train-shell.invalid"
        settings.readKey = "read"
        return settings
    }

    /// Answers the Train routes, or has no signal.
    private static func client(isOffline: @escaping @MainActor () -> Bool = { false }) -> SkillsAPIClient {
        SkillsAPIClient(baseURL: URL(string: "https://train-shell.invalid")!, readKey: "read", transport: { request in
            if await isOffline() { throw URLError(.notConnectedToInternet) }
            let body = request.url!.path.contains("routines") ? try APIJSONCoding.encode(TrainFixture.start)
                : try APIJSONCoding.encode(TrainFixture.home)
            return (body, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        })
    }

    /// Never the app's own folder, which on this simulator may hold a real workout.
    private static func files() -> LiveWorkoutFiles {
        LiveWorkoutFiles(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("train-shell-\(UUID().uuidString)", isDirectory: true))
    }

    private static func store(_ client: SkillsAPIClient?, still: Date? = nil) -> LiveWorkoutStore {
        LiveWorkoutStore(.init(client: { client }, scope: { "one" }, energy: { nil }, now: { still ?? Date() }, isReady: true,
                               defaults: UserDefaults(suiteName: "train-shell-\(UUID().uuidString)")!,
                               files: files()))
    }

    static func shell(width: CGFloat, page: ShellDestination, api: PhoneOutcomeAPIFake? = nil,
                              workout: LiveWorkout? = nil, still: Date? = nil) async throws -> Shell {
        let settings = settings(), store = store(client(), still: still), place = ShellPlace()
        await store.refreshHome()
        if let workout {
            store.adopt(home: TrainFixture.home, routine: nil, workout: workout, problem: nil)
        } else {
            try await store.start(routineID: "push-a")
        }
        let answers = try api ?? PhoneOutcomeAPIFake(unseen: phoneOutcomeList([], unseenCount: 0))
        let inbox = PhoneOutcomeInbox(clientProvider: { answers })
        let notifications = PhoneNotificationCoordinator(
            center: PhoneNotificationCenterFake(state: .denied), application: PhoneRemoteApplicationFake(),
            installation: NotificationInstallation(platform: .ios, storage: CoordinatorMemoryInstallationStorage()),
            environmentProvider: { nil }, appVersion: "t", inbox: inbox)
        let root = PhoneRootScreen(
            viewModel: .trainReview(TrainFixture.skills), settings: settings,
            energyStore: RecoveryEnergyStore(settings: settings, permitsRefresh: { false }), notifications: notifications,
            lampSpends: PhoneLampSpendBook(settings: settings), liveWorkout: store, runsLiveRefreshes: false,
            initialDestination: page, place: place)
        let host = try WorkoutViewHost(root.environment(\.workoutInstant, still).preferredColorScheme(.dark))
        host.window.frame = CGRect(x: 0, y: 0, width: width, height: 800)
        try await settle()
        return Shell(host: host, place: place, store: store, inbox: inbox)
    }

    private static func settle() async throws { try await Task.sleep(for: .milliseconds(700)) }

    @Test("A window made wide keeps the workout in front, and no result comes up as it turns")
    func widened() async throws {
        let outcome = try phoneOutcomeFixture()
        let shell = try await Self.shell(width: 402, page: .home,
                                         api: PhoneOutcomeAPIFake(unseen: try phoneOutcomeList([outcome], unseenCount: 1)))
        defer { shell.host.close() }
        shell.place.train.isWorkoutOpen = true
        try await Self.settle()
        await shell.inbox.refresh(evaluateLaunchRule: true)
        #expect(shell.inbox.presentedDetail == nil && shell.inbox.banner == nil)
        shell.host.window.frame.size.width = 1_100
        try await Self.settle()
        #expect(shell.inbox.presentedDetail == nil && shell.inbox.banner == nil)
        #expect(shell.place.train.isWorkoutOpen)
        // Left by the player, the same result comes up as it should.
        shell.place.train.isWorkoutOpen = false
        try await Self.settle()
        #expect(shell.inbox.presentedDetail == .canonical(outcome))
    }

    @Test("In the middle of a set, the weight half typed and the rest running, any window keeps all three")
    func windows() async throws {
        let workout = try #require(TrainBoards.scene(for: .workoutUpright)).workout
        let shell = try await Self.shell(width: 1_210, page: .train, workout: workout)
        defer { shell.host.close() }
        shell.place.train.isWorkoutOpen = true
        let row = try #require(workout.current)
        // The board's rest, counted from now.
        shell.store.change { $0.moveRest(by: Date.now.timeIntervalSince(TrainFixture.instant), now: TrainFixture.instant) }
        shell.place.train.panel = .weight(row)
        shell.place.train.typed = "82"
        let kept = shell.store.workout
        #expect((kept?.rest?.endsAt ?? .distantPast) > .now)
        for (width, height) in [(1_210, 834), (834, 1_194), (744, 1_133), (600, 834), (375, 667), (1_210, 834)] {
            shell.host.window.frame = CGRect(x: 0, y: 0, width: width, height: height)
            try await Self.settle()
            #expect(shell.place.train.isWorkoutOpen && shell.place.train.panel == .weight(row), "\(width)")
            #expect(shell.place.train.typed == "82", "\(width)")
            #expect(shell.store.workout == kept, "\(width)")
            if let folder = ProcessInfo.processInfo.environment["TRAIN_PHOTOS"] {
                try windowPicture(shell.host.window).pngData()?.write(to: URL(fileURLWithPath: "\(folder)/window-\(width).png"))
            }
        }
    }

    @Test("The finish of a routine with a long name is whole in any window",
          .notBeforeARelease("reads a long name in six sizes of window"))
    func finishWindows() async throws {
        let drawn = try #require(TrainBoards.scene(for: .save)).workout
        var kept = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(drawn)) as? [String: Any])
        kept["title"] = "Shoulders, Arms and a Bit of Core"
        let workout = try JSONDecoder().decode(LiveWorkout.self, from: JSONSerialization.data(withJSONObject: kept))
        let shell = try await Self.shell(width: 1_210, page: .train, workout: workout)
        defer { shell.host.close() }
        shell.place.train.isWorkoutOpen = true
        await shell.store.beginFinish()
        for (width, height) in [(1_210, 834), (834, 1_194), (744, 1_133), (600, 834), (402, 874), (375, 667)] {
            shell.host.window.frame = CGRect(x: 0, y: 0, width: width, height: height)
            for asks in [false, true] {
                shell.place.train.panel = asks ? .discard : nil
                try await Self.settle()
                if let folder = ProcessInfo.processInfo.environment["TRAIN_PHOTOS"] {
                    try windowPicture(shell.host.window).pngData()?.write(to: URL(fileURLWithPath: "\(folder)/finish-\(width)\(asks ? "-discard" : "").png"))
                }
                let text = try PageReading(shell.host.window).text.lowercased()
                for word in asks ? ["discard 16 sets", "goes with them", "keep them"] : ["arms and a bit", "16 sets", "xp waiting", "shoulders 54", "keep going"] {
                    #expect(text.contains(word), "\(width): \(word) in \(text)")
                }
            }
        }
    }

    @Test("The rest's alert, tapped, brings the workout in front of a result left open")
    func tappedAlert() async throws {
        let shell = try await Self.shell(width: 402, page: .home)
        defer { shell.host.close() }
        shell.inbox.presentedDetail = .canonical(try phoneOutcomeFixture())
        try await Self.settle()
        #expect(shell.inbox.presentedDetail != nil)
        PhoneWorkoutRouter.shared.pending = true
        try await Self.settle()
        #expect(shell.place.train.isWorkoutOpen && shell.inbox.presentedDetail == nil && !PhoneWorkoutRouter.shared.pending)
    }

    @Test("A tap on the Lock Screen's panel opens the workout, and a second one leaves it open")
    func panelLink() async throws {
        let shell = try await Self.shell(width: 402, page: .home)
        defer { shell.host.close() }
        for _ in 1...2 {
            #expect(PhoneWorkoutRouter.shared.open(TrainPanelLink.url))
            try await Self.settle()
            #expect(shell.place.train.isWorkoutOpen)
        }
    }

    @Test("A line of the icon's menu starts its workout, and the line of another then leaves that one open")
    func iconTap() async throws {
        let shell = try await Self.shell(width: 402, page: .home)
        defer { shell.host.close() }
        shell.store.discard()
        try await Self.settle()
        func tap(_ target: IconShortcut.Target) async throws {
            let line = IconShortcut(title: "", subtitle: nil, symbol: .lift, target: target)
            #expect(PhoneIconShortcutRouter.shared.open(try #require(PhoneIconShortcutRouter.item(line))))
            try await Self.settle()
            #expect(PhoneIconShortcutRouter.shared.pending == nil)
        }
        #expect(UIApplication.shared.shortcutItems?.first?.localizedTitle == "Start Push A")
        try await tap(.plan("yesterday's"))
        #expect(shell.store.workout == nil && !shell.place.train.isWorkoutOpen)
        try await tap(.routine("push-a"))
        let started = try #require(shell.store.workout)
        #expect(shell.place.train.isWorkoutOpen)
        #expect(UIApplication.shared.shortcutItems?.map(\.localizedTitle) == ["Back to Push A"])
        shell.place.train.isWorkoutOpen = false
        try await tap(.routine("legs"))
        #expect(shell.store.workout?.id == started.id && shell.place.train.isWorkoutOpen)
        // A page is looked at with the lift still going in its bar.
        try await tap(.page(.visitor))
        #expect(shell.store.workout?.id == started.id && !shell.place.train.isWorkoutOpen)
        shell.store.discard()
        try await Self.settle()
        try await tap(.empty)
        let empty = try #require(shell.store.workout)
        #expect(empty.id != started.id && empty.title == WorkoutLogCopy.workout && shell.place.train.isWorkoutOpen)
    }

    @Test("With no window, a notice of an event puts it among the lines on the icon, and an answer that fails changes nothing")
    func iconWake() async throws {
        func line(_ title: String, _ target: IconShortcut.Target) -> UIApplicationShortcutItem? {
            PhoneIconShortcutRouter.item(.init(title: title, subtitle: nil, symbol: .lift, target: target))
        }
        let before = [line("Start Push A", .plan("p1")), line("Stretch", .stretch), line("Empty workout", .empty)].compactMap(\.self)
        func titles() -> [String]? { UIApplication.shared.shortcutItems?.map(\.localizedTitle) }
        defer { UIApplication.shared.shortcutItems = [] }
        UIApplication.shared.shortcutItems = before
        let settings = Self.settings(), wake = IconShortcutWake()
        var answer: IconShortcuts.Live?
        var player: ReadRequestIdentity? = .current(settings)
        wake.services = .init(player: { player }, live: { if let answer { answer } else { throw URLError(.notConnectedToInternet) } }, hasLift: { false })
        #expect(await wake.eventBegan(isInFront: false) == .failed)
        #expect(titles() == before.map(\.localizedTitle))
        answer = .init(weekend: .init(startsAt: .now.addingTimeInterval(-3_600)), events: .init(enabled: true, active: nil, completed: []), hiddenWagerID: nil)
        #expect(await wake.eventBegan(isInFront: false) == .newData)
        #expect(titles() == ["Start Push A", "Bonus weekend", "Stretch", "Empty workout"])
        // With the app in front its own pages read it, and the icon waits until the app is left.
        answer = .init(weekend: nil, events: .init(enabled: true, active: nil, completed: []), hiddenWagerID: nil)
        #expect(await wake.eventBegan(isInFront: true) == .newData && wake.seenInFront == 1 && titles()?.count == 4)
        player = nil
        #expect(await wake.eventBegan(isInFront: false) == .noData && titles()?.count == 4)
    }

    @Test("With the workout gone, the same tap opens TRAIN")
    func panelLinkWithNoWorkout() async throws {
        let shell = try await Self.shell(width: 402, page: .home)
        defer { shell.host.close() }
        shell.store.discard()
        try await Self.settle()
        #expect(try !PageReading(shell.host.window).text.contains("push a"))
        #expect(PhoneWorkoutRouter.shared.open(TrainPanelLink.url))
        try await Self.settle()
        #expect(!shell.place.train.isWorkoutOpen)
        #expect(try PageReading(shell.host.window).text.contains("push a"))
    }

    @Test("On a small iPad a long routine name is whole beside a clock that has gone past the hour",
          .notBeforeARelease("a rare size: a long name on a small iPad"))
    func longName() async throws {
        let start = TrainFixture.start
        let named = TrainStartPayload(schemaVersion: start.schemaVersion, routineID: "long", title: "Shoulders, Arms and a Bit of Core",
                                      exercises: start.exercises, figures: start.figures, lastXP: nil)
        let shell = try await Self.shell(width: 744, page: .train, workout: LiveWorkout(named, id: UUID(), at: .now.addingTimeInterval(-4_450)))
        defer { shell.host.close() }
        shell.place.train.isWorkoutOpen = true
        try await Self.settle()
        // The reader misses a small colon at some screens' scales, or takes it for a dash.
        let words = try PageReading(shell.host.window).text.filter { $0 != ":" && $0 != "-" }
        for word in ["shoulders", "arms", "bit of core", "114"] { #expect(words.contains(word), "\(word) in \(words)") }
    }

    @Test("A comma after a word is drawn with its tail, and the name breaks over lines just as it did")
    func commaAfterAWord() throws {
        let name = "Shoulders, Arms and a Bit of Core", plain = Text(name).font(IronroadStyle.gameFont(size: 26))
        func picture(_ text: Text) throws -> Data {
            let renderer = ImageRenderer(content: text.foregroundStyle(.white).background(.black))
            renderer.scale = 2
            return try #require(renderer.uiImage?.pngData())
        }
        #expect(try picture(IronroadStyle.wordsText(name, size: 26)) != picture(plain))
        // In a figure only the comma that groups is drawn.
        #expect(try picture(IronroadStyle.numberText(name, size: 26)) == picture(plain))
        for width in stride(from: CGFloat(110), through: 420, by: 5) {
            func size(_ text: Text) -> CGSize {
                UIHostingController(rootView: text.fixedSize(horizontal: false, vertical: true).frame(width: width))
                    .sizeThatFits(in: CGSize(width: width, height: 2_000))
            }
            #expect(abs(size(IronroadStyle.wordsText(name, size: 26)).height - size(plain).height) < 3, "at \(width)")
        }
    }

    @Test("A level and three medals tied with you stay distinct even at either end of the strip",
          arguments: [false, true], [0.0, 500, 1_000])
    func stripBadges(large: Bool, metres: Double) {
        var stones = LevelStones(levels: [.endurance: 61])
        _ = stones.update(metres: metres, ahead: [], reached: [(.endurance, 62)])
        let ghosts = Medal.allCases.map { JourneyGhost(metres: metres, isMain: false, medal: $0) }
        let strip = RunStrip(you: metres, ghosts: ghosts, plannedMetres: 1_000, stones: stones)
        let width = large ? 820.0 : 280.0
        let badges = TrainRunStrip.Badges(strip, width: width, large: large)
        #expect(badges.pins == Array(repeating: width * strip.you, count: 4))
        #expect(badges.centres.count == 4)
        let sorted = badges.centres.sorted()
        for (left, right) in zip(sorted, sorted.dropFirst()) {
            #expect(right - left > badges.side)
        }
        for x in sorted {
            #expect(x - badges.side / 2 >= 0 && x + badges.side / 2 < width)
        }
    }

    /// As the drawings have them, at the widths they draw.
    @Test("The tiles of the levels in reach are as high as the boards draw them")
    func boardHeights() throws {
        let home = TrainFixture.home, pushA = try #require(home.suggested)
        func height(_ view: some View, _ width: CGFloat) -> CGFloat {
            UIHostingController(rootView: view.frame(width: width)).sizeThatFits(in: CGSize(width: width, height: 2_000)).height
        }
        let skills = SkillGridViewModel.trainReview(TrainFixture.skills).snapshots
        func tiles(_ sizes: TrainSizes) -> some View { TrainInReach(levels: pushA.inReach, record: nil, snapshots: skills, sizes: sizes) }
        for (name, measured, board) in [
            ("iPhone", height(tiles(.phone), 348), 104), ("iPad", height(tiles(.pad), 684), 164),
        ] as [(String, CGFloat, CGFloat)] {
            #expect(abs(measured - board) <= 0.5, "\(name) is \(measured), not \(board)")
        }
    }

    /// The way back is 48 high to a finger, and pushed all of the week's list 13 lower than TRAIN's.
    @Test("The line over the routines is as high with a way back, as the week has it, as without one", arguments: [390, 744] as [CGFloat])
    func oneHeightForBothWaysIn(width: CGFloat) {
        let layout = ShellLayout.make(size: CGSize(width: width, height: 874), inFight: false)
        func height(back: (() -> Void)?) -> CGFloat {
            UIHostingController(rootView: ChooserHeader(words: "ADD TO MONDAY 28", make: {}, back: back).environment(\.shellLayout, layout))
                .sizeThatFits(in: CGSize(width: width, height: 2_000)).height
        }
        #expect(height(back: {}) == layout.chooserLine && height(back: nil) == layout.chooserLine)
    }

    @Test("A routine's page opened with no signal is filled in when the signal is back")
    func routinePageAfterSignal() async throws {
        var isOffline = false
        let store = Self.store(Self.client(isOffline: { isOffline })), place = TrainPlace()
        await store.refreshHome()
        isOffline = true
        place.openRoutine("push-a", store)
        let host = try WorkoutViewHost(TrainPage(store: store, place: place, skills: .trainReview(TrainFixture.skills), openWorkout: {})
            .environment(\.shellLayout, ShellLayout.make(size: CGSize(width: 1_196, height: 800), inFight: false)))
        defer { host.close() }
        host.window.frame = CGRect(x: 0, y: 0, width: 1_100, height: 800)
        try await Self.settle()
        #expect(store.routines.page == nil && store.homeProblem == .noSignal)
        isOffline = false
        await store.refreshHome()
        try await Self.settle()
        #expect(store.routines.page?.document.id == "push-a")
    }

    /// The first one here, in a gym with no signal: nothing of it was kept by an earlier START.
    @Test("The routine TRAIN ticks starts with no signal, though it was never opened here")
    func cardStartsWithNoSignal() async throws {
        var isOffline = false
        let store = Self.store(Self.client(isOffline: { isOffline }))
        await store.refreshHome()
        let host = try WorkoutViewHost(TrainPage(store: store, place: TrainPlace(), skills: .trainReview(TrainFixture.skills), openWorkout: {}))
        defer { host.close() }
        try await Self.settle()
        isOffline = true
        try? await store.start(routineID: "push-a")
        #expect(store.workout?.title == "Push A")
    }

    @Test("Signed out, TRAIN offers to connect and not a START that does nothing")
    func signedOut() async throws {
        var client: SkillsAPIClient? = Self.client()
        let store = LiveWorkoutStore(.init(client: { client }, scope: { "one" }, energy: { nil }, isReady: true,
                                           defaults: UserDefaults(suiteName: "train-shell-\(UUID().uuidString)")!, files: Self.files()))
        await store.refreshHome()
        client = nil
        await store.refreshHome()
        let host = try WorkoutViewHost(TrainPage(store: store, place: TrainPlace(), skills: .trainReview(TrainFixture.skills), openWorkout: {}))
        defer { host.close() }
        try await Self.settle()
        let words = try PageReading(host.window).text
        #expect(words.contains(ConnectionCopy.promptTitle.lowercased()), "\(words)")
        #expect(!words.contains("start"), "\(words)")
    }

    @Test("An item found that is waiting behind a workout opens when its notification is tapped")
    func tappedFind() async throws {
        let selection = EquipmentDiscoveryNotificationSelection()
        let category = WorkoutOutcomeCategoryIdentifier.equipmentFound.rawValue
        let push: [AnyHashable: Any] = ["schema_version": 1, "event_id": try phoneOutcomeFixture().id, "route": "workout_outcome",
                                        "aps": ["category": category]]
        var left = 0
        let host = try WorkoutViewHost(Color.black.modifier(PhoneDiscoveryNoticeModifier(
            settings: Self.settings(), layout: ShellLayout.make(size: CGSize(width: 388, height: 800), inFight: false),
            mayPresent: false, leaveWorkout: { left += 1 }, presents: .constant(false), selection: selection)))
        defer { host.close() }
        try await Self.settle()
        selection.receive(push, categoryIdentifier: category)
        try await Self.settle()
        #expect(left == 0 && selection.findID != nil)
        selection.receive(push, categoryIdentifier: category, isTapped: true)
        try await Self.settle()
        #expect(left == 1 && selection.findID == nil)
    }
}
