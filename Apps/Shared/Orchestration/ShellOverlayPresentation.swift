import Foundation

/// Pure presentation state for the map-first phone shell.
///
/// The world map is the base layer and is never dismissed, so this type models
/// what is drawn *over* it rather than where the user is. Selecting the
/// destination that is already open dismisses back to the map, which makes each
/// navigation button a toggle rather than a separate place to be.
///
/// Depth is remembered per destination so that leaving a screen and returning
/// to it later lands where the user left off rather than resetting.
public struct ShellOverlayPresentation: Sendable, Equatable {
    /// How much of the map an open overlay is allowed to cover.
    public enum Coverage: Sendable, Equatable {
        /// A strip of map stays visible above the overlay and keeps animating.
        case partial
        /// The overlay has been pushed past its first level and covers the map.
        case full
    }

    /// Depth at which an overlay stops leaving a strip of map showing.
    /// One level deep is a sheet; anything deeper is a full-screen push with a
    /// conventional back button.
    public static let fullScreenDepth = 2

    public private(set) var openDestination: ShellDestination?
    private var rememberedDepth: [ShellDestination: Int] = [:]

    public init() {}

    public var isShowingMap: Bool { openDestination == nil }

    /// Every overlay whose navigation tree must remain mounted, in stable shell
    /// order rather than visit order. Dismissing or switching does not release
    /// a visited overlay's tree, so its own view state can survive a return.
    public var retainedDestinations: [ShellDestination] {
        ShellDestination.allCases.filter {
            $0 != .map && rememberedDepth[$0] != nil
        }
    }

    /// Zero on the map; at least one whenever an overlay is open.
    public var depth: Int {
        guard let openDestination else { return 0 }
        return depth(for: openDestination)
    }

    /// The remembered shell depth for one retained overlay.
    ///
    /// Map and destinations that have never been opened have no overlay tree,
    /// so their depth is zero.
    public func depth(for destination: ShellDestination) -> Int {
        guard destination != .map else { return 0 }
        return rememberedDepth[destination] ?? 0
    }

    public var coverage: Coverage {
        guard let openDestination else { return .partial }
        return coverage(for: openDestination)
    }

    /// Coverage for a retained overlay, derived from its independent depth.
    public func coverage(for destination: ShellDestination) -> Coverage {
        depth(for: destination) >= Self.fullScreenDepth ? .full : .partial
    }

    public var mapIsVisible: Bool { coverage == .partial }

    /// Which navigation button should render as selected.
    public var selectedButton: ShellDestination { openDestination ?? .map }

    public mutating func select(_ destination: ShellDestination) {
        guard destination != .map, destination != openDestination else {
            dismiss()
            return
        }
        openDestination = destination
        if rememberedDepth[destination] == nil {
            rememberedDepth[destination] = 1
        }
    }

    public mutating func dismiss() {
        openDestination = nil
    }

    public mutating func push() {
        guard let openDestination else { return }
        setDepth(depth + 1, for: openDestination)
    }

    public mutating func pop() {
        guard let openDestination else { return }
        setDepth(depth - 1, for: openDestination)
    }

    /// Records the real navigation depth reported by a retained overlay.
    ///
    /// An overlay's root is depth one. Map and destinations that have never
    /// been selected have no mounted tree and cannot be created by a stray
    /// depth callback.
    public mutating func setDepth(_ depth: Int, for destination: ShellDestination) {
        guard destination != .map, rememberedDepth[destination] != nil else {
            return
        }
        rememberedDepth[destination] = max(1, depth)
    }
}
