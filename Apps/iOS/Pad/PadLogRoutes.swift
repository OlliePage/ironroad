import IronroadCore
import SwiftUI

/// How the Log's pages are being drawn: laid over one another on an iPhone, or
/// standing in an iPad's panes. The pages and their words are the same ones.
struct LogLook: Equatable {
    /// What a tap on a workout, a skill, an exercise or a set does.
    enum Opening: Equatable {
        /// The page opens its own links.
        case byItself
        /// Home's stack, which keeps a list of what is open, over this workout.
        case inHome(String)
        /// The Skills tab's stack, which keeps a list too. The workout there is
        /// the one this row of a skill's history opened.
        case inSkills(Skill, SkillLedgerEntryPayload)
        /// The Log's own stack, which keeps a list of what is open.
        case inStack
        /// An iPad's column beside this one, or over it.
        case inPane
    }

    var isPad = false
    var opening = Opening.byItself
    /// The width a pane leaves for what it holds.
    var width: CGFloat = 0
    /// Either side of it, where the pane leaves no margin of its own accord.
    var margin: CGFloat?
    var picture: CGFloat = 64
    var isCompact = false
    /// How far it is from a row here to the pane its contents stand in, or nil
    /// where what it opens covers this page.
    var neck: CGFloat?
    /// The exercise that stands there before the player has opened one.
    var firstExercise: Int?

    static let iPhone = LogLook()

    func size(_ phone: CGFloat, _ pad: CGFloat) -> CGFloat { isPad ? pad : phone }

    func with<Value>(_ path: WritableKeyPath<LogLook, Value>, _ value: Value) -> LogLook {
        var copy = self
        copy[keyPath: path] = value
        return copy
    }
}

private struct LogLookKey: EnvironmentKey {
    static let defaultValue = LogLook.iPhone
}

extension EnvironmentValues {
    var logLook: LogLook {
        get { self[LogLookKey.self] }
        set { self[LogLookKey.self] = newValue }
    }
}

/// The Log's pages where another tab opens them. On an iPad they stand in that
/// tab's pane, which has margins already.
struct LogLookOutsideLog: ViewModifier {
    let isPad: Bool
    let opening: LogLook.Opening

    func body(content: Content) -> some View {
        if isPad {
            GeometryReader { proxy in
                content.environment(\.logLook, LogLook(isPad: true, opening: opening, width: proxy.size.width, margin: 0))
            }
        } else {
            content.environment(\.logLook, LogLook.iPhone.with(\.opening, opening))
        }
    }
}

/// A link to one of the Log's pages.
struct PhoneLogLink<Destination: View, Label: View>: View {
    let route: LogRoute
    /// The set that made it, on a new best's card.
    var bestSet: Int?
    @ViewBuilder let destination: () -> Destination
    @ViewBuilder let label: () -> Label
    @Environment(\.logLook) private var look

    var body: some View {
        switch look.opening {
        case .byItself:
            NavigationLink {
                // An iPad's pages have no stone of their own to cover the system's colour.
                if look.isPad { destination().containerBackground(.clear, for: .navigation) } else { destination() }
            } label: {
                label()
            }
            .phoneLinkIndicatorHidden()
        case .inSkills(let skill, let entry):
            NavigationLink(value: SkillsRoute.inWorkout(skill, entry, route), label: label).phoneLinkIndicatorHidden()
        case .inHome(let id):
            NavigationLink(value: HomeRoute.inWorkout(id: id, route), label: label).phoneLinkIndicatorHidden()
        case .inStack: NavigationLink(value: route, label: label).phoneLinkIndicatorHidden()
        case .inPane: PadLogLink(route: route, bestSet: bestSet, label: label)
        }
    }
}

/// A row or tile whose contents open in the pane beside it. The one that is
/// open wears the bronze outline, joined to that pane.
private struct PadLogLink<Label: View>: View {
    let route: LogRoute
    let bestSet: Int?
    @ViewBuilder let label: () -> Label
    @Environment(\.logLook) private var look
    @Environment(LogPlace.self) private var place: LogPlace?
    /// A tile further in has others between it and the pane, and is not joined.
    @State private var isAtEdge = false

    private var isChosen: Bool {
        look.neck != nil && place?.isShowing(route, asBest: bestSet != nil, first: look.firstExercise) == true
    }

    var body: some View {
        Button { place?.open(route, bestSet: bestSet) } label: {
            label().environment(\.isPadLogChosen, isChosen)
        }
        .padHover()
        .padChosen(isChosen, joins: isAtEdge ? .trailing : nil, gap: look.neck ?? 0)
        .onGeometryChange(for: Bool.self) { proxy in
            guard let page = proxy.bounds(of: .named(PadLogColumn.space)) else { return false }
            return abs(page.maxX - proxy.size.width) < 2
        } action: { isAtEdge = $0 }
        .zIndex(isChosen ? 1 : 0)
    }
}

private struct PadLogChosenKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Whether what this row opens is on show beside it.
    var isPadLogChosen: Bool {
        get { self[PadLogChosenKey.self] }
        set { self[PadLogChosenKey.self] = newValue }
    }
}

/// A page's one column: at a phone's margins, or filling an iPad's pane. On
/// iPad the page itself runs on under the gap beside it, so that a chosen row's
/// neck is not cut off at the pane's edge.
struct PhoneLogColumn: ViewModifier {
    var sides: CGFloat = 12
    @Environment(\.logLook) private var look

    @ViewBuilder
    func body(content: Content) -> some View {
        if look.isPad {
            content.modifier(PadLogColumn())
        } else {
            content
                .frame(maxWidth: 700)
                .padding(.horizontal, sides)
                .padding(.top, 8)
                .padding(.bottom, 28)
        }
    }
}

struct PadLogColumn: ViewModifier {
    static let space = "pad.log.column"
    @Environment(\.logLook) private var look

    static func sides(isCompact: Bool) -> CGFloat { isCompact ? 14 : 18 }

    func body(content: Content) -> some View {
        content
            .coordinateSpace(.named(Self.space))
            .frame(width: look.width)
            .padding(.horizontal, look.margin ?? Self.sides(isCompact: look.isCompact))
            .padding(.vertical, look.isCompact ? 12 : 16)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Rows of one kind stand closer together than a pane's sections do.
struct PhoneLogRows<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.logLook) private var look

    var body: some View {
        if look.isPad {
            VStack(spacing: look.isCompact ? 5 : 7) { content }
        } else {
            content
        }
    }
}

extension View {
    /// Keeps a page where it was scrolled to when it moves to another pane.
    func padLogScroll(_ route: LogRoute) -> some View { modifier(PadLogScroll(key: route)) }

    /// The house font at an iPad's size, on words an iPhone sets otherwise.
    func padLogFont(_ size: CGFloat) -> some View { modifier(PadLogFont(size: size)) }

    /// A dark slab holding one fact, such as what a workout cost in Energy.
    func logSlab(border: Color = IronroadStyle.phoneBronze.opacity(0.62), seed: UInt64) -> some View {
        modifier(LogSlab(border: border, seed: seed))
    }
}

private struct PadLogFont: ViewModifier {
    let size: CGFloat
    @Environment(\.logLook) private var look

    func body(content: Content) -> some View {
        if look.isPad { content.font(IronroadStyle.gameFont(size: size)) } else { content }
    }
}

private struct LogSlab: ViewModifier {
    let border: Color
    let seed: UInt64
    @Environment(\.logLook) private var look

    func body(content: Content) -> some View {
        if look.isPad {
            content.padLogBox(fill: IronroadStyle.inset.opacity(0.45), border: IronroadStyle.phoneBronze.opacity(0.55), radius: 5)
        } else {
            content.stoneSurface(IronroadStyle.well, border: border, cornerRadius: 5, seed: seed)
        }
    }
}

extension View {
    func padLogBox(fill: Color, border: Color, radius: CGFloat) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(border, lineWidth: 1).allowsHitTesting(false))
    }
}

struct PadLogScroll: ViewModifier {
    let key: LogRoute
    @Environment(\.logLook) private var look
    @Environment(LogPlace.self) private var place: LogPlace?

    func body(content: Content) -> some View {
        if look.isPad, let place { content.modifier(KeptScroll(key: key, place: place)) } else { content }
    }
}

private struct KeptScroll: ViewModifier {
    let key: LogRoute
    let place: LogPlace
    @State private var position: ScrollPosition

    init(key: LogRoute, place: LogPlace) {
        self.key = key
        self.place = place
        _position = State(initialValue: ScrollPosition(y: place.scroll[key] ?? 0))
    }

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
                place.scroll[key] = y
            }
    }
}
