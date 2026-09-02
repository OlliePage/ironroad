@testable import FitnessXPAppOrchestration
import Foundation
import Testing

@Suite("World map camera")
struct WorldMapCameraTests {
    private let content = MapSize(width: 1_024, height: 4_096)
    private let viewport = MapSize(width: 390, height: 700)

    @Test("A focus point in open country is centred in the viewport")
    func centresTheFocus() {
        let camera = WorldMapCamera(content: content, viewport: viewport)
        let offset = camera.offset(focusing: MapPoint(x: 512, y: 2_000))
        #expect(offset.x == 195 - 512)
        #expect(offset.y == 350 - 2_000)
    }

    @Test("The camera never scrolls past the top of the map")
    func clampsAtTheTop() {
        let camera = WorldMapCamera(content: content, viewport: viewport)
        let offset = camera.offset(focusing: MapPoint(x: 512, y: 10))
        #expect(offset.y == 0)
    }

    @Test("The camera never scrolls past the bottom of the map")
    func clampsAtTheBottom() {
        let camera = WorldMapCamera(content: content, viewport: viewport)
        let offset = camera.offset(focusing: MapPoint(x: 512, y: 4_090))
        #expect(offset.y == viewport.height - content.height)
    }

    @Test("The camera never scrolls past the left or right edge")
    func clampsHorizontally() {
        let camera = WorldMapCamera(content: content, viewport: viewport)
        #expect(camera.offset(focusing: MapPoint(x: 0, y: 2_000)).x == 0)
        #expect(
            camera.offset(focusing: MapPoint(x: 1_024, y: 2_000)).x
                == viewport.width - content.width
        )
    }

    @Test("Content narrower than the viewport is pinned rather than floated")
    func smallContentIsPinned() {
        let camera = WorldMapCamera(
            content: MapSize(width: 200, height: 300),
            viewport: viewport
        )
        let offset = camera.offset(focusing: MapPoint(x: 100, y: 150))
        #expect(offset.x == 0)
        #expect(offset.y == 0)
    }

    @Test("An open overlay lifts the focus into the visible strip")
    func obscuredBottomLiftsTheFocus() {
        let camera = WorldMapCamera(
            content: content,
            viewport: viewport,
            obscuredBottomFraction: 0.6
        )
        // 40% of 700 is 280 visible, so the focus centres at y = 140.
        let offset = camera.offset(focusing: MapPoint(x: 512, y: 2_000))
        #expect(offset.y == 140 - 2_000)
    }

    @Test("An obscured viewport clamps the bottom edge to the visible strip")
    func obscuredBottomUsesVisibleHeightForClamping() {
        let camera = WorldMapCamera(
            content: content,
            viewport: viewport,
            obscuredBottomFraction: 0.6
        )

        let offset = camera.offset(focusing: MapPoint(x: 512, y: 4_090))

        #expect(offset.y == -3_816)
    }

    @Test("Content between visible and full height scrolls within the visible strip")
    func intermediateContentHeightUsesVisibleHeightForClamping() {
        let camera = WorldMapCamera(
            content: MapSize(width: 200, height: 500),
            viewport: viewport,
            obscuredBottomFraction: 0.6
        )

        let offset = camera.offset(focusing: MapPoint(x: 100, y: 500))

        #expect(offset.x == 0)
        #expect(offset.y == -220)
    }

    @Test("A fully obscured viewport does not divide by zero")
    func fullyObscuredIsSafe() {
        let camera = WorldMapCamera(
            content: content,
            viewport: viewport,
            obscuredBottomFraction: 1.0
        )
        let offset = camera.offset(focusing: MapPoint(x: 512, y: 2_000))
        #expect(offset.y.isFinite)
    }

    @Test("The obscured fraction is clamped to a sane range")
    func obscuredFractionIsClamped() {
        let over = WorldMapCamera(
            content: content, viewport: viewport, obscuredBottomFraction: 4.0
        )
        let under = WorldMapCamera(
            content: content, viewport: viewport, obscuredBottomFraction: -2.0
        )
        #expect(over.obscuredBottomFraction == 1.0)
        #expect(under.obscuredBottomFraction == 0.0)
    }

    @Test("Non-finite obscured fractions are normalised deterministically")
    func nonFiniteObscuredFractionsAreNormalised() {
        let notANumber = WorldMapCamera(
            content: content,
            viewport: viewport,
            obscuredBottomFraction: .nan
        )
        let positiveInfinity = WorldMapCamera(
            content: content,
            viewport: viewport,
            obscuredBottomFraction: .infinity
        )
        let negativeInfinity = WorldMapCamera(
            content: content,
            viewport: viewport,
            obscuredBottomFraction: -.infinity
        )

        #expect(notANumber.obscuredBottomFraction == 0)
        #expect(positiveInfinity.obscuredBottomFraction == 1)
        #expect(negativeInfinity.obscuredBottomFraction == 0)
    }

    @Test("A NaN viewport height exposes zero visible height")
    func nanViewportHeightHasNoVisibleHeight() {
        let camera = WorldMapCamera(
            content: content,
            viewport: MapSize(width: 390, height: .nan)
        )

        #expect(camera.visibleHeight == 0)
    }

    @Test("An infinite viewport height exposes zero visible height")
    func infiniteViewportHeightHasNoVisibleHeight() {
        let camera = WorldMapCamera(
            content: content,
            viewport: MapSize(width: 390, height: .infinity),
            obscuredBottomFraction: 1
        )

        #expect(camera.visibleHeight == 0)
    }

    @Test("A negative viewport height exposes zero visible height")
    func negativeViewportHeightHasNoVisibleHeight() {
        let camera = WorldMapCamera(
            content: content,
            viewport: MapSize(width: 390, height: -700),
            obscuredBottomFraction: 0.6
        )

        #expect(camera.visibleHeight == 0)
    }

    @Test("Ordinary and zero viewport heights keep their visible heights")
    func validViewportHeightsAreUnchanged() {
        let ordinary = WorldMapCamera(
            content: content,
            viewport: viewport,
            obscuredBottomFraction: 0.6
        )
        let zero = WorldMapCamera(
            content: content,
            viewport: MapSize(width: 390, height: 0),
            obscuredBottomFraction: 0.6
        )

        #expect(ordinary.visibleHeight == 280)
        #expect(zero.visibleHeight == 0)
    }

    @Test("A zero-sized viewport produces a finite offset")
    func zeroViewportIsSafe() {
        let camera = WorldMapCamera(
            content: content,
            viewport: MapSize(width: 0, height: 0)
        )
        let offset = camera.offset(focusing: MapPoint(x: 512, y: 2_000))
        #expect(offset.x.isFinite)
        #expect(offset.y.isFinite)
    }

    @Test("Non-finite or negative dimensions fail safe")
    func invalidDimensionsReturnZero() {
        let invalidCameras = [
            WorldMapCamera(
                content: MapSize(width: .nan, height: 4_096),
                viewport: viewport
            ),
            WorldMapCamera(
                content: MapSize(width: 1_024, height: .infinity),
                viewport: viewport
            ),
            WorldMapCamera(
                content: MapSize(width: -1, height: 4_096),
                viewport: viewport
            ),
            WorldMapCamera(
                content: content,
                viewport: MapSize(width: -.infinity, height: 700)
            ),
            WorldMapCamera(
                content: content,
                viewport: MapSize(width: 390, height: .nan)
            ),
            WorldMapCamera(
                content: content,
                viewport: MapSize(width: 390, height: -1)
            ),
        ]

        for camera in invalidCameras {
            #expect(camera.offset(focusing: MapPoint(x: 512, y: 2_000)) == .zero)
        }
    }

    @Test("A non-finite focus fails safe")
    func nonFiniteFocusReturnsZero() {
        let camera = WorldMapCamera(content: content, viewport: viewport)
        let invalidFocusPoints = [
            MapPoint(x: .nan, y: 2_000),
            MapPoint(x: 512, y: .infinity),
            MapPoint(x: -.infinity, y: 2_000),
        ]

        for focus in invalidFocusPoints {
            #expect(camera.offset(focusing: focus) == .zero)
        }
    }

    @Test("Finite focus points outside the content clamp to its edges")
    func outOfRangeFocusClamps() {
        let camera = WorldMapCamera(content: content, viewport: viewport)

        #expect(camera.offset(focusing: MapPoint(x: -100, y: -200)) == .zero)
        #expect(
            camera.offset(focusing: MapPoint(x: 2_000, y: 5_000))
                == MapPoint(x: -634, y: -3_396)
        )
    }
}
