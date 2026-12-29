import Foundation
import IronroadCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Where the parts of iPad's Plan your week stand, from the page's own size.
struct PlanPageLayout: Equatable, Sendable {
    /// The routines stand at the right of the week, the page's full height.
    /// Without the width for that they stand under the day.
    let isBeside: Bool
    let navigation: CGRect
    let strip: CGRect
    let day: CGRect
    private(set) var routines: CGRect
    /// The routines stand over the day while they are searched.
    private(set) var coversDay = false
    /// And over the week too, in a window too low for that to be enough.
    private(set) var coversWeek = false
    /// The week's totals and Save.
    let foot: CGRect
    let saveWidth: CGFloat
    /// What the panes scroll in where a window is too short to hold them both.
    /// Otherwise the whole page, and nothing but the panes themselves scrolls.
    private(set) var viewport: CGRect
    private(set) var scrolls: Bool
    let iconSize: CGFloat

    static let besideWidth: CGFloat = 960
    static let gap: CGFloat = 14
    static let columnGap: CGFloat = 18
    static let navigationHeight: CGFloat = 44
    /// Two columns of folders need this much, inside the pane.
    static let twoColumnWidth: CGFloat = 640
    private static let shortestDay: CGFloat = 290
    private static let shortestRoutines: CGFloat = 320
    /// The bar that a hardware keyboard has at the foot of the screen is lower.
    private static let lowestKeyboard: CGFloat = 120
    /// The routines' own head, and a row or two under it.
    private static let shortestSearch: CGFloat = 240

    /// How tall the panes' content is, inside `viewport`.
    var contentHeight: CGFloat { (scrolls ? routines.maxY : viewport.maxY) - viewport.minY }

    /// While a search is typed with the on-screen keyboard over the page's foot,
    /// `covered` of it. Upright that hides what the search finds, so the
    /// routines go up over the day and end above the keyboard.
    func searching(covered: CGFloat) -> PlanPageLayout {
        let bottom = foot.maxY - covered - Self.gap
        guard !isBeside, covered >= Self.lowestKeyboard, min(bottom, viewport.maxY) - routines.minY < Self.shortestSearch else { return self }
        var layout = self
        layout.coversDay = true
        layout.coversWeek = bottom - day.minY < Self.shortestSearch
        let top = layout.coversWeek ? 0 : day.minY
        layout.routines = CGRect(x: 0, y: top, width: routines.width, height: max(0, bottom - top))
        layout.viewport = CGRect(x: 0, y: 0, width: navigation.width, height: foot.maxY)
        layout.scrolls = false
        return layout
    }

    static func make(size: CGSize) -> PlanPageLayout {
        let isBeside = size.width >= besideWidth
        let isTall = size.height >= 780, isShort = size.height < 620
        // Upright, a small iPad gives the height to the two panes under the week.
        let isSmall = isBeside ? isShort : size.height < 1_000
        let tile: CGFloat = isSmall ? 128 : (isBeside ? isTall : size.width >= 800) ? 172 : 148
        let foot: CGFloat = isBeside && isTall ? 66 : isShort ? 54 : 60
        let pane: CGFloat = size.width >= 1_150 ? 424 : size.width >= 1_030 ? 386 : 366
        let column = max(0, isBeside ? size.width - pane - columnGap : size.width)
        let strip = CGRect(x: 0, y: navigationHeight + gap, width: column, height: tile)
        let bottom = CGRect(x: 0, y: max(0, size.height - foot), width: column, height: foot)
        let top = strip.maxY + gap
        let left = max(0, bottom.minY - gap - top)

        let day: CGRect, routines: CGRect
        if isBeside {
            day = CGRect(x: 0, y: top, width: column, height: left)
            routines = CGRect(x: column + columnGap, y: 0, width: pane, height: size.height)
        } else {
            let height = max(shortestDay, ((left - gap) * (isSmall ? 0.5 : 0.47)).rounded(.down))
            day = CGRect(x: 0, y: top, width: column, height: height)
            routines = CGRect(x: 0, y: day.maxY + gap, width: column, height: max(shortestRoutines, left - gap - height))
        }
        let scrolls = !isBeside && routines.maxY > top + left + 1
        return PlanPageLayout(
            isBeside: isBeside, navigation: CGRect(x: 0, y: 0, width: column, height: navigationHeight), strip: strip,
            day: day, routines: routines, foot: bottom,
            saveWidth: size.width >= 1_150 ? 190 : size.width >= 640 ? 150 : 120,
            viewport: scrolls ? CGRect(x: 0, y: top, width: column, height: left) : CGRect(origin: .zero, size: size),
            scrolls: scrolls, iconSize: tile >= 172 ? 56 : tile >= 148 ? 48 : 40)
    }
}

/// What is under the finger on Plan your week: routines and past sessions to
/// add to a day, or a planned session on its way to another.
enum PlanDrag: Codable, Hashable, Sendable {
    case adding(routineIDs: Set<String>, pastSessionIDs: Set<String>)
    case moving(planID: String, from: Date)

    /// One of several ticked takes them all along; any other goes alone.
    static func routine(_ id: String, picked: Set<String>, pickedPast: Set<String>) -> PlanDrag {
        picked.contains(id) ? .adding(routineIDs: picked, pastSessionIDs: pickedPast)
                            : .adding(routineIDs: [id], pastSessionIDs: [])
    }

    static func pastSession(_ id: String, picked: Set<String>, pickedPast: Set<String>) -> PlanDrag {
        pickedPast.contains(id) ? .adding(routineIDs: picked, pastSessionIDs: pickedPast)
                                : .adding(routineIDs: [], pastSessionIDs: [id])
    }

    /// Only today and later can be planned, and a session is on its own day already.
    func canLand(on tile: XPForecastWeekModel.Tile) -> Bool {
        guard tile.canPlan else { return false }
        if case .moving(_, let day) = self { return day != tile.day.start }
        return true
    }

    /// What of it the day does not have yet, once it was let go of there while
    /// the week had the plans `before`; nil when the day has it all.
    func waiting(for tile: XPForecastWeekModel.Tile, before: Set<String>) -> PlanDrag? {
        switch self {
        case .moving(let planID, _):
            return tile.sessions.contains { $0.planID == planID } ? nil : self
        case .adding(let routines, let past):
            let arrived = Set(tile.sessions.filter { !before.contains($0.planID) }.compactMap(\.routineID))
            let left = (routines.subtracting(arrived), past.subtracting(arrived))
            return left.0.isEmpty && left.1.isEmpty ? nil : .adding(routineIDs: left.0, pastSessionIDs: left.1)
        }
    }

    func carries(routineID: String) -> Bool {
        if case .adding(let routines, _) = self { return routines.contains(routineID) }
        return false
    }

    func carries(pastSessionID: String) -> Bool {
        if case .adding(_, let past) = self { return past.contains(pastSessionID) }
        return false
    }
}

/// Which folders stand open in the iPad's list of routines before the player
/// has opened or folded any. On iPhone they are all folded, for want of room.
enum PlanFolders {
    static let headingHeight: CGFloat = 44
    static let rowHeight: CGFloat = 50

    /// Every folder whose rows still fit under all the headings, from the top;
    /// the first of them even where none does, so that the list is never only
    /// headings. `columns` of them stand side by side.
    static func openAtFirst(_ folders: [(key: String, rows: Int)], headings: Int, height: CGFloat) -> Set<String> {
        var room = height - CGFloat(headings) * headingHeight
        var open: Set<String> = []
        for folder in folders where folder.rows > 0 {
            let rows = CGFloat(folder.rows) * rowHeight
            guard rows <= room else { continue }
            open.insert(folder.key)
            room -= rows
        }
        if open.isEmpty, let first = folders.first(where: { $0.rows > 0 }) { open.insert(first.key) }
        return open
    }

    /// The folders down each of two columns: each goes under the shorter one, in order.
    static func columns(_ folders: [(key: String, rows: Int)]) -> (left: [String], right: [String]) {
        var left: [String] = [], right: [String] = [], leftRows = 0, rightRows = 0
        for folder in folders {
            if leftRows <= rightRows {
                left.append(folder.key)
                leftRows += folder.rows + 1
            } else {
                right.append(folder.key)
                rightRows += folder.rows + 1
            }
        }
        return (left, right)
    }
}

/// One line of a planned session on its day's card: an exercise or activity,
/// what is planned of it, and its XP where there is an estimate.
struct PlanSessionLine: Equatable, Identifiable, Sendable {
    let id: Int
    let title: String
    let detail: String
    let xp: Double?

    static func lines(for session: XPForecastSessionPayload) -> [PlanSessionLine] {
        let gaps = XPForecastGapNotice(coverage: session.coverage, exercises: session.exercises)
        var rows: [(String, String, Double?)] = session.exercises.map { exercise in
            guard exercise.unweightedSetCount == exercise.sets.count, !exercise.sets.isEmpty else {
                return (exercise.title, XPForecastText.summary(exercise.sets), exercise.xp)
            }
            return (exercise.title, XPForecastGapNotice.unweighedBody, nil)
        }
        rows += session.activities.map { ($0.title, "", $0.xp) }
        rows += gaps.unweighed.filter { $0.exerciseID == nil }.map { ($0.title, XPForecastGapNotice.unweighedBody, nil) }
        rows += gaps.others.map { ($0.title, $0.line ?? "", nil) }
        return rows.enumerated().map { PlanSessionLine(id: $0.offset, title: $0.element.0, detail: $0.element.1, xp: $0.element.2) }
    }
}

enum PlanDayText {
    /// "+5"; "?" for a day whose estimate leaves something out and gains no
    /// level without it, which "+0" would call worth nothing.
    static func levels(_ tile: XPForecastWeekModel.Tile) -> String? {
        if tile.levels > 0 { return "+\(tile.levels)" }
        return tile.sessions.contains { !$0.coverage.isComplete } ? "?" : nil
    }

    /// The names on a day's tile: what was done there, then what is planned or was missed.
    /// Two lines fit; more than that is only counted: "3 sessions".
    static func titles(_ tile: XPForecastWeekModel.Tile) -> [String] {
        let all = (tile.actual?.titles ?? []) + tile.sessions.map(\.title) + tile.missed
        return all.count > 2 ? [XPForecastFolderFolding.summary(sessionCount: all.count, tickedCount: 0)] : all
    }
}
