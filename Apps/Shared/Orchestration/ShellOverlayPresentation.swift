import Foundation

/// Destinations are overlays over the persistent journey, including the Map
/// chart. Each tab toggles its own panel; switching preserves independent
/// navigation trees and never passes through the uncovered journey.
public struct ShellOverlayPresentation: Sendable, Equatable {
    public private(set) var openDestination: ShellDestination?
    private var rememberedDepth: [ShellDestination: Int] = [:]

    public init() {}

    public var isShowingJourney: Bool { openDestination == nil }
    public var selectedButton: ShellDestination? { openDestination }

    /// Stable identity keeps each visited destination's navigation and scroll
    /// state alive, including the chart's zoom and the Settings form draft.
    public var retainedDestinations: [ShellDestination] {
        ShellDestination.allCases.filter { rememberedDepth[$0] != nil }
    }

    public var depth: Int {
        openDestination.map { depth(for: $0) } ?? 0
    }

    public func depth(for destination: ShellDestination) -> Int {
        rememberedDepth[destination] ?? 0
    }

    public mutating func select(_ destination: ShellDestination) {
        guard destination != openDestination else {
            dismiss()
            return
        }
        openDestination = destination
        if rememberedDepth[destination] == nil {
            rememberedDepth[destination] = 1
        }
    }

    public mutating func dismiss() { openDestination = nil }

    public mutating func push() {
        guard let openDestination else { return }
        setDepth(depth + 1, for: openDestination)
    }

    public mutating func pop() {
        guard let openDestination else { return }
        setDepth(depth - 1, for: openDestination)
    }

    public mutating func setDepth(_ depth: Int, for destination: ShellDestination) {
        guard rememberedDepth[destination] != nil else { return }
        rememberedDepth[destination] = max(1, depth)
    }
}
