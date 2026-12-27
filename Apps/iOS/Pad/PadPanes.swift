import IronroadCore
import SwiftUI

/// The pieces every iPad page is put together from: a pane, the bronze outline
/// of what is chosen, and the line that joins it to what it opened.
enum PadPanes {
    static let gap: CGFloat = 14
    static let cornerRadius: CGFloat = 12
    static let neckHeight: CGFloat = 30
    static let outline = PhoneShellOverlayLayout.outlineColour
    static let outlineWidth: CGFloat = 1.5
    static let neck = Color(red: 0.14, green: 0.16, blue: 0.12)
    /// Reading text and buttons stop growing here, however wide the pane.
    static let readingWidth: CGFloat = 620
    static let buttonWidth: CGFloat = 360

    /// A page's own measured width decides how many panes stand side by side.
    static let twoPanes: CGFloat = 640
    static let threePanes: CGFloat = 960

    /// The house font's sizes at an iPad's distance from the eye.
    enum Size {
        static let caption: CGFloat = 15
        static let small: CGFloat = 16
        static let body: CGFloat = 18
        static let button: CGFloat = 20
        static let cardTitle: CGFloat = 26
        static let pageTitle: CGFloat = 32
    }
}

private struct ShellPaneDepthKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    /// How many pages lie under this one in the iPhone's stack that, on iPad,
    /// stand beside it instead. Back is drawn only for what is really covered.
    var shellPaneDepth: Int {
        get { self[ShellPaneDepthKey.self] }
        set { self[ShellPaneDepthKey.self] = newValue }
    }
}

/// A pane that pages push inside. Its first page has no Back, because what it
/// was opened from is still in view beside it.
///
/// `depth` is the iPhone depth of that first page: `PhoneShellNavigationDepth.firstPush`
/// for a page the iPhone pushes over a tab's own.
struct PadDetailStack<Route: Hashable, Root: View, Destination: View>: View {
    @Binding var path: [Route]
    var depth = PhoneShellNavigationDepth.firstPush
    @ViewBuilder let root: () -> Root
    @ViewBuilder let destination: (Route) -> Destination

    var body: some View {
        NavigationStack(path: $path) {
            root()
                .containerBackground(.clear, for: .navigation)
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: Route.self) { route in
                    destination(route)
                        .containerBackground(.clear, for: .navigation)
                        .environment(\.shellPaneDepth, depth - PhoneShellNavigationDepth.root)
                }
        }
        .environment(\.shellPaneDepth, depth - PhoneShellNavigationDepth.root)
    }
}

extension View {
    /// The pane that holds what was opened: darker than the page, in the same
    /// bronze as the page's own edge.
    func padWorkPane(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: PadPanes.cornerRadius)
                .fill(Color(red: 0.063, green: 0.071, blue: 0.051).opacity(0.72)))
            .overlay(RoundedRectangle(cornerRadius: PadPanes.cornerRadius)
                .strokeBorder(PadPanes.outline, lineWidth: PadPanes.outlineWidth).allowsHitTesting(false))
    }

    /// The bronze outline of the row or card whose contents are open.
    /// `joins` draws the short neck to the pane beside or below it, across
    /// `gap`. Only a neighbour is joined: a line run through other things on
    /// the way reads as a mistake.
    /// `fill` is the neck's, where what is joined is not the usual dark green.
    func padChosen(_ isChosen: Bool, joins edge: Edge? = nil, gap: CGFloat = PadPanes.gap,
                   cornerRadius: CGFloat = 7, fill: Color = PadPanes.neck) -> some View {
        overlay {
            if isChosen {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(PadPanes.outline, lineWidth: PadPanes.outlineWidth)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: edge == .bottom ? .bottom : .trailing) {
            if isChosen, let edge { PadNeck(edge: edge, gap: gap, fill: fill) }
        }
    }

    /// The open page's keys: buttons nobody sees, because a shortcut on a
    /// button works without anything having to be in focus first. While
    /// something lies over the page the keys are that thing's.
    func padPageKeys(_ isOpen: Bool, @ViewBuilder _ keys: @escaping () -> some View) -> some View {
        modifier(PadPageKeys(isOpen: isOpen, keys: keys))
    }

    /// What Command-R, which is the menu's, reads again on the open page
    /// besides the shell's own stores.
    func padRefreshes(_ isOpen: Bool, _ refresh: @escaping @MainActor () async -> Void) -> some View {
        modifier(PadRefreshes(isOpen: isOpen, refresh: refresh))
    }

    /// How much of this a docked keyboard covers. The shell stands still when
    /// one opens, so a page that is typed in makes the room for it.
    func padKeyboardRoom(_ room: Binding<CGFloat>) -> some View {
        modifier(PadKeyboardRoom(room: room))
    }

    /// The pointer lights only what a tap would act on. A finger sees nothing.
    func padHover(cornerRadius: CGFloat = 7) -> some View {
        contentShape(.hoverEffect, RoundedRectangle(cornerRadius: cornerRadius))
            .hoverEffect(.highlight)
    }
}

extension EnvironmentValues {
    /// False while the Power level card, the notifications or a whole screen
    /// lies over the shell's pages.
    @Entry var pageTakesKeys = true
    /// False on iPad while a page is only kept. Made narrow, the window lays
    /// every kept page out as an iPhone's, and what was a card on one of them
    /// would come up as a sheet over whichever page is being read.
    @Entry var pageIsInFront = true
}

extension Binding {
    /// What a sheet shows, while its page is in front. Behind another it waits.
    func waiting<Item>(unless isInFront: Bool) -> Binding where Value == Item? {
        Binding(get: { isInFront ? wrappedValue : nil }, set: { if isInFront { wrappedValue = $0 } })
    }
}

private struct PadPageKeys<Keys: View>: ViewModifier {
    let isOpen: Bool
    @ViewBuilder let keys: () -> Keys
    @Environment(\.pageTakesKeys) private var takesKeys

    func body(content: Content) -> some View {
        content.background {
            if isOpen, takesKeys {
                ZStack { keys() }.frame(width: 0, height: 0).opacity(0).allowsHitTesting(false)
            }
        }
    }
}

private struct PadKeyboardRoom: ViewModifier {
    @Binding var room: CGFloat
    @State private var bottom: CGFloat = 0
    @State private var keyboardTop: CGFloat?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { bottom = $0 }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) {
                keyboardTop = Self.keyboardTop($0)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                keyboardTop = nil
            }
            .onChange(of: max(0, bottom - (keyboardTop ?? .infinity))) { room = $1 }
    }

    /// The top of a docked keyboard. A floating one takes no room.
    private static func keyboardTop(_ note: Notification) -> CGFloat? {
        guard let window = UIApplication.shared.ironroadWindow, let frame = note.keyboardFrameInWindow else { return nil }
        return frame.height > 0 && frame.maxY >= window.bounds.maxY - 1 ? frame.minY : nil
    }
}

@MainActor
private extension UIApplication {
    var ironroadWindow: UIWindow? { connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first }
}

@MainActor
extension Notification {
    /// Where the keyboard will stand, in the window's own terms: iOS says it in
    /// the screen's, and an iPad's window need not fill the screen.
    var keyboardFrameInWindow: CGRect? {
        guard let onScreen = userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
              let window = UIApplication.shared.ironroadWindow else { return nil }
        return window.convert(onScreen, from: ((object as? UIScreen) ?? window.screen).coordinateSpace)
    }
}

private struct PadRefreshes: ViewModifier {
    let isOpen: Bool
    let refresh: @MainActor () async -> Void
    @Environment(ShellPlace.self) private var shell: ShellPlace?

    func body(content: Content) -> some View {
        content.onChange(of: shell?.refreshRequests) { if isOpen { Task { await refresh() } } }
    }
}

/// The neck by itself. `padChosen` draws it; a page draws it where a scrolling
/// list would cut it off, or where a floating card meets the row that opened it.
struct PadNeck: View {
    let edge: Edge
    let gap: CGFloat
    var fill: Color = PadPanes.neck

    var body: some View {
        let sideways = edge == .trailing
        // It overlaps both outlines by their own width, so neither shows through it.
        let length = gap + 2 * PadPanes.outlineWidth
        Rectangle().fill(fill)
            .overlay(alignment: sideways ? .top : .leading) { line(sideways) }
            .overlay(alignment: sideways ? .bottom : .trailing) { line(sideways) }
            .frame(width: sideways ? length : PadPanes.neckHeight, height: sideways ? PadPanes.neckHeight : length)
            .offset(x: sideways ? gap + PadPanes.outlineWidth : 0, y: sideways ? 0 : gap + PadPanes.outlineWidth)
            .allowsHitTesting(false)
    }

    private func line(_ sideways: Bool) -> some View {
        Rectangle().fill(PadPanes.outline)
            .frame(width: sideways ? nil : PadPanes.outlineWidth, height: sideways ? PadPanes.outlineWidth : nil)
    }
}
