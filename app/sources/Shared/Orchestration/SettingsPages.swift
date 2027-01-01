import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Everything in Settings that can stand open. The raw value is the end of its
/// row's identifier, and stays when a page's name changes.
public enum SettingsPage: String, Hashable, CaseIterable, Sendable {
    case connectors
    case name = "player-name"
    case bodyWeight = "body-mass"
    case fadingSpeed = "fading-speed"
    case notifications
    case wiki
    case whatsNew = "whats-new"
    case privacy

    // In Connectors, which has everything that Ironroad is joined to.
    case connection
    case health = "cardio"
    case hevy
    case watch
    case diagnostics = "workout-diagnostics"

    // In Apple Health.
    case heartRates = "heart-rates"
    case howItCounts = "how-it-counts"
    case deleteHealth = "delete-health"
    #if DEBUG
    case avatarLab = "avatar-proof"
    #endif

    /// The page whose row opens this one. Nil for a row of the list itself.
    public var parent: SettingsPage? {
        switch self {
        case .connection, .health, .hevy, .watch, .diagnostics: .connectors
        case .heartRates, .howItCounts, .deleteHealth: .health
        default: nil
        }
    }

    /// From the list down to this page, itself included.
    public var path: [SettingsPage] { (parent?.path ?? []) + [self] }

    public var title: String {
        switch self {
        case .connectors: "Connectors"
        case .name: "Display name"
        case .bodyWeight: "Body weight"
        case .fadingSpeed: "Atrophy speed"
        case .notifications: "Notifications"
        case .wiki: "Wiki"
        case .whatsNew: "What's new"
        case .privacy: "Privacy"
        case .connection: "Apple account"
        case .health: WorkoutLogCopy.appleHealth
        case .hevy: "Hevy"
        case .watch: "Apple Watch"
        case .diagnostics: "Something missing?"
        case .heartRates: "Heart rates"
        case .howItCounts: "How it all counts"
        case .deleteHealth: "Delete Health data"
        #if DEBUG
        case .avatarLab: "Avatar lab — live 3D proof"
        #endif
        }
    }

    /// What its row says. A heading over the row may have said some of it.
    public var rowTitle: String {
        switch self {
        case .fadingSpeed: "Speed"
        case .deleteHealth: "Delete what Health brought"
        default: title
        }
    }

    public var symbol: String {
        switch self {
        case .connectors, .connection: "link"
        case .name: "person.text.rectangle"
        case .bodyWeight: "scalemass"
        case .fadingSpeed: "hourglass"
        case .notifications: "bell"
        case .wiki: "book"
        case .whatsNew, .howItCounts: "newspaper"
        case .privacy: "hand.raised"
        case .health, .hevy: "figure.run"
        case .watch: "applewatch"
        case .diagnostics: "arrow.triangle.2.circlepath"
        case .heartRates: "heart"
        case .deleteHealth: "trash"
        #if DEBUG
        case .avatarLab: "person"
        #endif
        }
    }
}

/// One line of the list: a page, or a switch that works on the spot.
public enum SettingsRow: Hashable, Sendable {
    case page(SettingsPage)
    case pause
    case sound
    case vibration
    case lockScreenPanel
}

/// What the Settings list holds, in order, on iPhone and iPad alike. A new row
/// is a new line here, and a case in each list's `row(_:)`. Anything that brings
/// training in or takes the player's name goes in Connectors instead.
public struct SettingsList: Equatable, Sendable {
    public struct Section: Equatable, Sendable, Identifiable {
        /// Connectors and the guide need no section heading.
        public let title: String
        public let rows: [SettingsRow]
        public var id: SettingsRow { rows[0] }
    }

    public let sections: [Section]

    /// `missing` names the rows whose part of the app is not running, such as
    /// in a proof or a test. They are left out. Vibration has a row on an
    /// iPhone, for an iPad cannot do it. The Lock Screen's panel has a row only
    /// while the server has it switched on.
    public init(missing: Set<SettingsRow> = [], showsVibration: Bool = false, showsLockScreenPanel: Bool = false) {
        var feel: [SettingsRow] = [.page(.notifications), .sound]
        if showsVibration { feel.append(.vibration) }
        if showsLockScreenPanel { feel.append(.lockScreenPanel) }
        sections = [
            ("", [.page(.connectors)]),
            ("YOU", [.page(.name), .page(.bodyWeight)]),
            ("ATROPHY", [.page(.fadingSpeed), .pause]),
            ("ALERTS, SOUND AND FEEL", feel),
            ("", [.page(.wiki), .page(.whatsNew), .page(.privacy)])
        ].compactMap { (title: String, rows: [SettingsRow]) in
            let rows = rows.filter { !missing.contains($0) }
            return rows.isEmpty ? nil : Section(title: title, rows: rows)
        }
    }

    public var pages: [SettingsPage] {
        sections.flatMap(\.rows).compactMap { if case .page(let page) = $0 { page } else { nil } }
    }

    /// What an iPad shows before the player has chosen anything.
    public func first(isConnected: Bool) -> SettingsPage { isConnected ? .connectors : .connection }

    /// The page an arrow key moves to, or nil at either end. From a page inside
    /// another it moves as from the row that is lit.
    public func page(_ steps: Int, from page: SettingsPage) -> SettingsPage? {
        guard let index = pages.firstIndex(of: page.path[0]), pages.indices.contains(index + steps) else { return nil }
        return pages[index + steps]
    }

    /// What the iPhone's stack holds when `chosen` was picked on a wider page.
    public static func phonePath(to chosen: SettingsPage?) -> [SettingsPage] { chosen?.path ?? [] }
}

/// How an iPad's page shares its width between the list and what is open.
public struct SettingsPadLayout: Equatable, Sendable {
    /// Below this two panes would each be narrower than an iPhone's page, so
    /// the iPhone's own Settings is shown instead.
    public static let narrowest: CGFloat = 580

    /// A pane this wide has the month beside the weight rather than under it.
    public static let monthBeside: CGFloat = 660

    public let listWidth: CGFloat
    public let gap: CGFloat
    public let panePadding: CGFloat
    /// The rows share the height of a tall page and never fall below a comfortable touch.
    public let rowHeight: CGFloat
    public let paneWidth: CGFloat
    /// Two columns inside what is open.
    public var hasTwoColumns: Bool { paneWidth >= 540 }
    /// Room for a month of days without pushing the button under it away.
    public let showsMonth: Bool
    /// An iPad mini on its side, where every line has to earn its height.
    public let isLow: Bool

    public init?(size: CGSize, rows: Int) {
        guard size.width >= Self.narrowest, size.height > 0 else { return nil }
        listWidth = switch size.width {
        case 1_150...: 420
        case 1_000...: 380
        case 800...: 360
        case 660...: 304
        default: 270
        }
        gap = size.width >= 800 ? 14 : 12
        panePadding = size.width >= 800 ? 16 : 12
        // Four headings, the space round them, and the version at the foot.
        rowHeight = min(76, max(56, ((size.height - 330) / CGFloat(max(1, rows))).rounded(.down)))
        paneWidth = size.width - listWidth - gap
        // Beside the other fields the month needs little height; under them, a tall page.
        showsMonth = size.height >= (paneWidth >= Self.monthBeside ? 800 : 1_040)
        isLow = size.height < 700
    }

    /// An iPhone's page, which draws what an iPad's narrowest pane does.
    public static let phone = SettingsPadLayout()
    private init() {
        (listWidth, gap, panePadding, rowHeight, paneWidth) = (0, 0, 14, 54, 356)
        (showsMonth, isLow) = (false, false)
    }
}
