import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Everything in Settings that can stand open. The raw value is the end of its
/// row's identifier.
public enum SettingsPage: String, Hashable, CaseIterable, Sendable {
    case bodyWeight = "body-mass"
    case name = "player-name"
    case sleep
    case everyWorkoutCounts = "cardio"
    case mindfulness
    case fadingSpeed = "fading-speed"
    case decay
    case notifications
    case connection
    case privacy
    case diagnostics = "workout-diagnostics"
    case whatsNew = "whats-new"
    #if DEBUG
    case avatarLab = "avatar-proof"
    #endif

    /// The iPhone keeps these three in the list itself, folded under their
    /// switches. An iPad has the room to open them beside it.
    public var isPhonePage: Bool {
        switch self {
        case .sleep, .mindfulness, .decay: false
        default: true
        }
    }

    public var title: String {
        switch self {
        case .bodyWeight: "Body weight"
        case .name: FriendsCopy.yourName
        case .sleep: "Sleep recovery"
        case .everyWorkoutCounts: WorkoutLogCopy.everyWorkoutCounts
        case .mindfulness: "Mindfulness from Health"
        case .fadingSpeed: "Atrophy speed"
        case .decay: "Pause atrophy"
        case .notifications: "Notifications"
        case .connection: "Connection"
        case .privacy: "Privacy"
        case .diagnostics: "Workout diagnostics"
        case .whatsNew: "What's new"
        #if DEBUG
        case .avatarLab: "Avatar lab — live 3D proof"
        #endif
        }
    }

    public var symbol: String {
        switch self {
        case .bodyWeight: "scalemass"
        case .name: "person.text.rectangle"
        case .sleep: "moon"
        case .everyWorkoutCounts: "figure.run"
        case .mindfulness: "sparkles"
        case .fadingSpeed: "hourglass"
        case .decay: "pause.circle"
        case .notifications: "bell"
        case .connection: "link"
        case .privacy: "hand.raised"
        case .diagnostics: "waveform.path"
        case .whatsNew: "newspaper"
        #if DEBUG
        case .avatarLab: "person"
        #endif
        }
    }
}

/// One line of the list: a page, or something done on the spot.
public enum SettingsRow: Hashable, Sendable {
    case page(SettingsPage)
    case sound
    case vibration
    case lockScreenPanel
    case padHeart
    case welcome
}

/// What the Settings list holds, in order, on iPhone and iPad alike. A new row
/// is a new line here, and a case in each list's `row(_:)`.
public struct SettingsList: Equatable, Sendable {
    public struct Section: Equatable, Sendable, Identifiable {
        public let title: String
        public let rows: [SettingsRow]
        public var id: String { title }
    }

    public let sections: [Section]

    /// `missing` names the pages whose part of the app is not running, such as
    /// in a proof or a test. Their rows are left out. Vibration has a row on an
    /// iPhone, for an iPad cannot do it. The Lock Screen's panel has a row only while the server has it switched on, and the iPad's heart
    /// rate only on an iPhone with a Watch.
    public init(missing: Set<SettingsPage> = [], showsVibration: Bool = false, showsLockScreenPanel: Bool = false, showsPadHeart: Bool = false) {
        func present(_ rows: [SettingsRow]) -> [SettingsRow] {
            rows.filter { if case .page(let page) = $0 { !missing.contains(page) } else { true } }
        }
        var switches: [SettingsRow] = []
        if showsVibration { switches.append(.vibration) }
        if showsLockScreenPanel { switches.append(.lockScreenPanel) }
        if showsPadHeart { switches.append(.padHeart) }
        sections = [
            Section(title: "YOUR PREFERENCES", rows: present([
                .page(.bodyWeight), .page(.name), .page(.sleep), .page(.everyWorkoutCounts), .page(.mindfulness),
                .page(.fadingSpeed), .page(.decay), .page(.notifications), .sound
            ]) + switches),
            Section(title: "CONNECTION & SUPPORT", rows: present([
                .page(.connection), .page(.privacy), .page(.diagnostics), .page(.whatsNew), .welcome
            ]))
        ]
    }

    public var pages: [SettingsPage] {
        sections.flatMap(\.rows).compactMap { if case .page(let page) = $0 { page } else { nil } }
    }

    /// What an iPad shows before the player has chosen anything.
    public func first(isConnected: Bool) -> SettingsPage {
        isConnected ? pages.first ?? .connection : .connection
    }

    /// The page an arrow key moves to, or nil at either end.
    public func page(_ steps: Int, from page: SettingsPage) -> SettingsPage? {
        guard let index = pages.firstIndex(of: page), pages.indices.contains(index + steps) else { return nil }
        return pages[index + steps]
    }

    /// What the iPhone's stack holds when `chosen` was picked on a wider page.
    public static func phonePath(to chosen: SettingsPage?) -> [SettingsPage] {
        chosen.map { $0.isPhonePage ? [$0] : [] } ?? []
    }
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
        // Two headings, the space round them, and the version at the foot.
        rowHeight = min(96, max(64, ((size.height - 196) / CGFloat(max(1, rows))).rounded(.down)))
        paneWidth = size.width - listWidth - gap
        // Beside the other fields the month needs little height; under them, a tall page.
        showsMonth = size.height >= (paneWidth >= Self.monthBeside ? 800 : 1_040)
        isLow = size.height < 700
    }
}
