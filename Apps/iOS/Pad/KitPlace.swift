import IronroadCore
import Observation
import SwiftUI

/// What is chosen in the bag or on the body, and what is under way with it.
///
/// The iPhone's Inventory and Worn Equipment and the iPad's one page for both
/// all keep it here, so a chest being opened, a lamp being rubbed, a mix half
/// chosen and an answer still on its way outlive the page that asked.
@MainActor @Observable
final class KitPlace {
    /// For a page drawn outside the shell, in a preview or a test.
    static let standalone = KitPlace()

    enum Page { case phone, pad }

    /// A piece the server has not yet said is on.
    struct Pending: Equatable {
        let id: String
        let slot: WornSlot
    }

    // MARK: Shared by both layouts

    /// The first ingredient of a mix, while the second is being chosen.
    var mixingFrom: ItemID?
    /// What the last mix or drink said.
    var bagNotice: BagDrinkPresentation.Notice?
    var mixIsUpdating = false
    @ObservationIgnored var mixGeneration = UUID()
    /// The slot whose menu is open.
    var menuIndex: Int?
    var pendingDrop: OwnedEquipmentItemPayload?
    var casket: PhoneSealedRewardDetail?
    var rubbingLamp: EventBagSelection?
    /// How far that rub has got.
    private(set) var ritual = LampRitualSession()
    var showsOverflow = false
    var showsLampRecovery = false
    var showsStall = false
    /// A Whetstone is out, and its skill being chosen.
    var showsWhetstone = false
    /// Why the last change of kit did not happen, from the bag and from the body.
    var wearNotice: String?
    var takeOffNotice: String?
    var repairNotice: GearRepairNotice?
    /// The piece whose repair is being answered.
    var repairing: ItemID?
    /// Changes with the account, so an answer meant for the last one says nothing to this one.
    @ObservationIgnored private(set) var account = UUID()

    // MARK: The iPhone's sheet, pushed page and parchment

    var selectedBagItem: EventBagSelection?
    var examinedCopyID: String?
    var readingClueID: String?

    // MARK: The iPad's item pane

    private(set) var choice: KitChoice?
    /// False for the item the page opened at by itself, which the iPhone's page must not open.
    private(set) var choiceIsThePlayers = false
    /// Whether the page has had its one chance to choose for itself.
    @ObservationIgnored private(set) var hasOpened = false
    /// The row open in More items.
    var overflowChoice: String?
    var pending: Pending?
    /// Slots kept for pieces on their way back to the bag.
    @ObservationIgnored var landing: [String: Int] = [:]

    /// Which of the two pages drew last, so each knows when it takes over from the other.
    @ObservationIgnored private(set) var shown: Page?

    func choose(_ choice: KitChoice?, byPlayer: Bool = true) {
        if self.choice != choice { self.choice = choice; repairNotice = nil }
        if choiceIsThePlayers != byPlayer { choiceIsThePlayers = byPlayer }
        hasOpened = true
    }

    /// The choice after the bag or the body changed; still the player's if it was before.
    func follow(from old: KitContents, to new: KitContents) {
        guard let choice else { return }
        let next = KitSelection.following(choice, from: old, to: new)
        if next != choice { self.choice = next }
    }

    /// From the moment the hold is full until the light has gone. The rail and
    /// its shortcuts rest until then, so nothing takes the player from the answer.
    var isRubbing: Bool {
        guard rubbingLamp != nil else { return false }
        return switch ritual.phase {
        case .applying, .revealing: true
        case .choosing, .selected, .result, .failed: false
        }
    }

    func rub(_ stack: ItemStack) {
        ritual = LampRitualSession()
        rubbingLamp = .init(stack: stack)
    }

    /// Whether something of the bag's is open or half done, beyond an item to look at.
    var isUnderWay: Bool {
        casket != nil || rubbingLamp != nil || mixingFrom != nil || pendingDrop != nil || showsOverflow || showsLampRecovery || showsWhetstone || showsStall
    }

    /// Whether this page has just taken over from the other one.
    func takesOver(_ page: Page) -> Bool {
        defer { shown = page }
        return shown != nil && shown != page
    }

    func clear() {
        mixingFrom = nil
        bagNotice = nil
        mixIsUpdating = false
        mixGeneration = UUID()
        account = UUID()
        menuIndex = nil
        pendingDrop = nil
        casket = nil
        rubbingLamp = nil
        ritual = LampRitualSession()
        showsOverflow = false
        showsLampRecovery = false
        showsStall = false
        showsWhetstone = false
        wearNotice = nil
        takeOffNotice = nil
        repairNotice = nil
        repairing = nil
        selectedBagItem = nil
        examinedCopyID = nil
        readingClueID = nil
        choice = nil
        choiceIsThePlayers = false
        hasOpened = false
        overflowChoice = nil
        pending = nil
        landing = [:]
    }

    #if DEBUG
    /// The words after the page's name in `--ironroad-open=`, for a picture or
    /// a screen test that starts with something already open. The page acts on
    /// them once it has a bag to act on (`PadKitReview`).
    @ObservationIgnored private(set) var reviewWords: [String] = []
    /// Stands in for the window crossing the iPad's width, which no launch argument can do.
    var reviewPage: Page?
    /// And for the iPad being turned, or its window resized.
    var reviewSize: CGSize?

    func open(_ words: [String]) { reviewWords = words }
    func takeReviewWords() -> [String] {
        defer { reviewWords = [] }
        return reviewWords
    }
    #endif

    /// Which of the two pages the shell's frame calls for.
    func page(in style: ShellLayout.Style) -> Page {
        #if DEBUG
        if let reviewPage { return reviewPage }
        #endif
        return style == .pad ? .pad : .phone
    }
}

/// A value of the kit's that has to outlive the iPhone page showing it. It
/// reads and binds as `@State` does.
@MainActor @propertyWrapper
struct KitKept<Value>: DynamicProperty {
    @Environment(ShellPlace.self) private var shell: ShellPlace?
    @Environment(\.pageIsInFront) private var isInFront
    private let path: ReferenceWritableKeyPath<KitPlace, Value>
    /// What a sheet is told while its page is behind another.
    private let closed: Value?

    init(_ path: ReferenceWritableKeyPath<KitPlace, Value>) {
        self.path = path
        closed = nil
    }

    init(sheet path: ReferenceWritableKeyPath<KitPlace, Value>) where Value == Bool {
        self.path = path
        closed = false
    }

    init<Item>(sheet path: ReferenceWritableKeyPath<KitPlace, Value>) where Value == Item? {
        self.path = path
        closed = .some(nil)
    }

    private var place: KitPlace { shell?.kit ?? .standalone }

    var wrappedValue: Value {
        get { place[keyPath: path] }
        nonmutating set { place[keyPath: path] = newValue }
    }

    var projectedValue: Binding<Value> {
        let place = place, path = path, waiting = isInFront ? nil : closed
        // A sheet taken down with its page can still report itself closed. By
        // then the iPad's page has what it showed, and must not lose it.
        return Binding(get: { waiting ?? place[keyPath: path] },
                       set: { if place.shown != .pad, waiting == nil { place[keyPath: path] = $0 } })
    }
}
