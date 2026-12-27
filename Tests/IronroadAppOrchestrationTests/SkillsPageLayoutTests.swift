import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("Shell Skills page")
struct SkillsPageLayoutTests {
    /// The page inside each iPad's panel, less the margin under its foot.
    private static let pages: [(name: String, size: CGSize, arrangement: SkillsPageLayout.Arrangement)] = [
        ("13-inch landscape", CGSize(width: 1214, height: 861), .threeColumns),
        ("11-inch landscape", CGSize(width: 1048, height: 663), .threeColumns),
        ("mini landscape", CGSize(width: 971, height: 573), .threeColumns),
        ("13-inch portrait", CGSize(width: 870, height: 1205), .gridAbove),
        ("11-inch portrait", CGSize(width: 684, height: 1045), .gridAbove),
        ("mini portrait", CGSize(width: 594, height: 968), .gridAbove),
        ("two thirds of an 11-inch", CGSize(width: 640, height: 663), .gridBeside),
    ]

    @Test("Each size gets its own arrangement, and all fifteen tiles fit without scrolling")
    func arrangements() {
        for page in Self.pages {
            let layout = SkillsPageLayout(size: page.size)
            #expect(layout.arrangement == page.arrangement, "\(page.name)")
            let columns = CGFloat(layout.tilesPerRow), rows = 15 / columns
            #expect(columns * layout.tile.width + (columns - 1) * 6 <= layout.gridWidth + 0.01, "\(page.name)")
            let grid = SkillsPageLayout.powerRowHeight + layout.totalHeight + 14
                + rows * layout.tile.height + (rows - 1) * 6
            #expect(grid <= page.size.height, "\(page.name)")
            #expect(layout.tile.width >= 44 && layout.tile.height >= 44, "\(page.name)")
            #expect(layout.tileIcon + 28 <= layout.tile.height, "\(page.name): the picture clears the name")
        }
    }

    @Test("The parts keep inside the page, and none lies on another")
    func frames() {
        for page in Self.pages {
            let layout = SkillsPageLayout(size: page.size)
            let frames = layout.frames(gridHeight: 380)
            let bounds = CGRect(origin: .zero, size: page.size)
            #expect(bounds.contains(frames.grid) && bounds.contains(frames.beside), "\(page.name)")
            #expect(!frames.grid.intersects(frames.beside), "\(page.name)")
            guard layout.arrangement != .gridBeside else { continue }
            #expect(frames.beside.contains(frames.skill) && frames.beside.contains(frames.record), "\(page.name)")
            #expect(frames.record.minX - frames.skill.maxX == layout.columnGap, "\(page.name)")
            #expect(frames.record.maxX == page.size.width && frames.record.maxY == page.size.height, "\(page.name)")
        }
    }

    @Test("What stands beside the grid keeps a readable width")
    func columns() {
        for page in Self.pages {
            let layout = SkillsPageLayout(size: page.size)
            #expect(layout.skillWidth >= 280, "\(page.name)")
            switch layout.arrangement {
            case .threeColumns:
                #expect(page.size.width - layout.gridWidth - layout.skillWidth - 2 * layout.columnGap >= 300, "\(page.name)")
            case .gridAbove:
                #expect(page.size.width - layout.skillWidth - layout.columnGap >= 290, "\(page.name)")
            case .gridBeside:
                #expect(layout.gridWidth + layout.columnGap + layout.skillWidth <= page.size.width, "\(page.name)")
            }
            #expect(layout.liftPicture.truncatingRemainder(dividingBy: 32) == 0)
            #expect(layout.historyPicture.truncatingRemainder(dividingBy: 32) == 0)
        }
    }

    @Test("An arrow key moves one tile and stops at the edge")
    func neighbours() {
        func next(_ index: Int, _ move: SkillsPageLayout.Move, _ tilesPerRow: Int) -> Int? {
            SkillsPageLayout.neighbour(of: index, move, tilesPerRow: tilesPerRow, count: 15)
        }
        #expect(next(0, .right, 3) == 1 && next(2, .right, 3) == nil)
        #expect(next(0, .left, 3) == nil && next(4, .left, 3) == 3)
        #expect(next(0, .up, 3) == nil && next(4, .up, 3) == 1)
        #expect(next(12, .down, 3) == nil && next(4, .down, 3) == 7)
        #expect(next(4, .right, 5) == nil && next(4, .down, 5) == 9)
    }

    // MARK: - The same place in both layouts

    private static let lift = LiftRecordPayload(
        key: "bench press", name: "Bench Press", skill: .chest, variants: [], sessions: 3, workingSets: 9,
        repetitions: 60, bestEstimatedOneRepMaxKilograms: 90, lifetimeVolumeKilograms: 4_000, firstLoggedAt: nil,
        milestones: [], nextMilestone: nil)

    private static func entry(_ id: String, workout: String = "w", exercise: Int? = 0, kind: String = "earned",
                              details: Bool = true, parent: String? = nil) -> SkillLedgerEntryPayload {
        SkillLedgerEntryPayload(id: id, workoutID: workout, workoutTitle: "Push", occurredAt: Date(timeIntervalSince1970: 0),
            exerciseIndex: exercise, exerciseTitle: exercise == nil ? nil : "Bench Press", setCount: 3, xp: 100,
            kind: kind, detailsAvailable: details, parentWorkoutID: parent)
    }

    @Test("With nothing opened an iPad shows the last skill looked at, else the first, and the iPhone still shows the grid")
    func nothingOpened() {
        #expect(SkillsOpen(path: [], lastViewed: nil).skill == .chest)
        #expect(SkillsOpen(path: [], lastViewed: .biceps).skill == .biceps)
        #expect(SkillsOpen(path: [], lastViewed: .biceps).record == .xpHistory)
    }

    @Test("What was opened on one layout is what is open on the other",
          arguments: [Skill.chest, .endurance])
    func samePlace(skill: Skill) {
        let sets = SkillsRoute.sets(skill, Self.entry("a"), version: 1)
        for record in [SkillsOpen.Record.xpHistory, .lift(Self.lift)] {
            let path = SkillsOpen.path(skill, record, pushed: [sets])
            let open = SkillsOpen(path: path, lastViewed: .prayer)
            #expect(open.skill == skill && open.record == record && open.pushed == [sets])
            #expect(SkillsOpen.path(open.skill, open.record, pushed: open.pushed) == path)
        }
    }

    @Test("A mindful award is a page on iPhone and unfolds in place on iPad")
    func award() {
        let award = SkillsRoute.mindful(.prayer, Self.entry("a"), version: 1)
        let path = SkillsOpen.path(.prayer, .xpHistory, pushed: [award])
        #expect(path == [.skill(.prayer), award])
        let open = SkillsOpen(path: path, lastViewed: nil)
        #expect(open.award == award && open.pushed.isEmpty && open.record == .xpHistory)
        #expect(SkillsOpen(path: [.skill(.prayer)], lastViewed: nil).award == nil)
    }

    @Test("Only a lifting skill keeps its history on a page of its own")
    func historyPage() {
        #expect(SkillsOpen.path(.chest, .xpHistory) == [.skill(.chest), .xpHistory(.chest)])
        #expect(SkillsOpen.path(.prayer, .xpHistory) == [.skill(.prayer)])
        #expect(!SkillsOpen.holdsHistory([]) && !SkillsOpen.holdsHistory([.skill(.chest)]))
        #expect(SkillsOpen.holdsHistory([.skill(.prayer)]))
        #expect(SkillsOpen.holdsHistory(SkillsOpen.path(.chest, .xpHistory, pushed: [.workout(.chest, Self.entry("a"))])))
    }

    @Test("A page stays the same page when its row's figures are read again")
    func routeIdentity() {
        let reread = LiftRecordPayload(
            key: "bench press", name: "Bench Press", skill: .chest, variants: [], sessions: 4, workingSets: 12,
            repetitions: 80, bestEstimatedOneRepMaxKilograms: 95, lifetimeVolumeKilograms: 5_000, firstLoggedAt: nil,
            milestones: [], nextMilestone: nil)
        #expect(SkillsRoute.lift(.chest, Self.lift) == .lift(.chest, reread))
        #expect(SkillsRoute.sets(.chest, Self.entry("a"), version: 1) != .sets(.chest, Self.entry("a"), version: 2))
        #expect(SkillsRoute.sets(.chest, Self.entry("a"), version: 1) != .sets(.chest, Self.entry("b"), version: 1))
    }

    @Test("A history row opens its sets, its workout, its mindful award or nothing")
    func openedByRow() {
        func opened(_ entry: SkillLedgerEntryPayload, _ skill: Skill, version: Int? = 1) -> SkillsRoute? {
            SkillsRoute.opened(by: entry, of: skill, version: version)
        }
        let sets = Self.entry("a")
        #expect(opened(sets, .chest) == .sets(.chest, sets, version: 1))
        #expect(opened(sets, .chest, version: nil) == nil)
        let parented = Self.entry("b", workout: "activity-1", exercise: nil, details: false, parent: "w")
        #expect(opened(parented, .endurance) == .workout(.endurance, parented))
        let mindful = Self.entry("c", workout: "derived-0b2f6c1e-5a7d-4f3b-9c8e-1d2a3b4c5d6e", exercise: nil, details: false)
        #expect(opened(mindful, .prayer) == .mindful(.prayer, mindful, version: 1))
        #expect(opened(mindful, .flexibility) == nil)
        #expect(opened(Self.entry("d", exercise: nil, kind: "granted", details: false), .chest) == nil)
    }
}
