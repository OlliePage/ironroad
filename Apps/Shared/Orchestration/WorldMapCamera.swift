import Foundation

/// Where to draw the map so that a chosen point sits in view.
///
/// The camera follows the avatar rather than the avatar moving within a fixed
/// map, so there is always travelled ground behind and unrevealed route ahead.
/// Offsets are clamped to the map's edges so the viewport never shows past it.
public struct WorldMapCamera: Sendable, Equatable {
    public let content: MapSize
    public let viewport: MapSize

    /// Fraction of the viewport's height hidden behind an open overlay, `0...1`.
    /// The focus point is centred in what remains visible.
    public let obscuredBottomFraction: Double

    public init(
        content: MapSize,
        viewport: MapSize,
        obscuredBottomFraction: Double = 0
    ) {
        self.content = content
        self.viewport = viewport

        if obscuredBottomFraction.isNaN {
            self.obscuredBottomFraction = 0
        } else {
            self.obscuredBottomFraction = min(1, max(0, obscuredBottomFraction))
        }
    }

    /// Height of the strip of viewport not covered by an overlay.
    public var visibleHeight: Double {
        guard isValidDimension(viewport.height) else { return 0 }
        return viewport.height * (1 - obscuredBottomFraction)
    }

    public func offset(focusing focus: MapPoint) -> MapPoint {
        guard dimensionsAreValid, focus.x.isFinite, focus.y.isFinite else {
            return .zero
        }

        return MapPoint(
            x: clamp(
                viewport.width / 2 - focus.x,
                span: viewport.width,
                content: content.width
            ),
            y: clamp(
                visibleHeight / 2 - focus.y,
                span: visibleHeight,
                content: content.height
            )
        )
    }

    private var dimensionsAreValid: Bool {
        isValidDimension(content.width)
            && isValidDimension(content.height)
            && isValidDimension(viewport.width)
            && isValidDimension(viewport.height)
    }

    private func isValidDimension(_ dimension: Double) -> Bool {
        dimension.isFinite && dimension >= 0
    }

    /// Content is drawn at `offset`. To keep the visible span covered, the
    /// offset must be at most zero and at least `span - content`. When the
    /// content is smaller than that span the range inverts, so pin it to zero.
    private func clamp(_ proposed: Double, span: Double, content: Double) -> Double {
        guard content > span else { return 0 }
        return min(0, max(span - content, proposed))
    }
}
