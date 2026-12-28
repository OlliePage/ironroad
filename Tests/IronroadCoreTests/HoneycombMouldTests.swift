import Testing

@testable import IronroadCore

@Suite("Watch honeycomb mould")
struct HoneycombMouldTests {
    private let tolerance = 0.000_000_001
    private static let referenceCanvases = [
        (width: 162.0, height: 197.0),
        (width: 176.0, height: 215.0),
        (width: 184.0, height: 224.0),
        (width: 208.0, height: 248.0)
    ]

    @Test(
        "Every face in every launcher mould has exactly the same length",
        arguments: [46.0, 58.0, 61.0, 78.0]
    )
    func allSixEdgesAreEqual(width: Double) {
        let vertices = HoneycombMould.vertices(forWidth: width)
        let expectedEdge = width / HoneycombMould.rootThree

        #expect(vertices.count == 6)
        for index in vertices.indices {
            let start = vertices[index]
            let end = vertices[(index + 1) % vertices.count]
            #expect(abs(distance(from: start, to: end) - expectedEdge) < tolerance)
        }
    }

    @Test(
        "Every launcher cell uses one identical regular hexagon mould",
        arguments: referenceCanvases
    )
    func launcherCellsHaveOneSize(
        canvas: (width: Double, height: Double)
    ) {
        let metrics = WatchHoneycombMetrics(
            canvasWidth: canvas.width,
            canvasHeight: canvas.height
        )

        #expect(metrics.tileWidth == metrics.centreWidth)
        #expect(metrics.tileWidth == metrics.satelliteWidth)
        #expect(metrics.tileHeight == metrics.centreHeight)
        #expect(metrics.tileHeight == metrics.satelliteHeight)
        #expect(metrics.gap == 0)
        #expect(metrics.tileWidth >= 61)
        #expect(metrics.tileHeight >= 44)
    }

    @Test(
        "Every neighbouring face is parallel, full-length and equally spaced",
        arguments: referenceCanvases
    )
    func allNeighbouringFacesSlotTogether(
        canvas: (width: Double, height: Double)
    ) {
        let metrics = WatchHoneycombMetrics(
            canvasWidth: canvas.width,
            canvasHeight: canvas.height
        )
        let requiredDistance = metrics.tileWidth + metrics.gap

        for direction in HoneycombMould.FaceDirection.allCases {
            let normal = HoneycombMould.normal(for: direction)
            let offset = metrics.offset(for: direction)
            let normalDistance = offset.x * normal.x + offset.y * normal.y
            let tangentDistance = offset.x * -normal.y + offset.y * normal.x

            #expect(abs(normalDistance - requiredDistance) < tolerance)
            #expect(abs(tangentDistance) < tolerance)

            let centreFace = projectedFace(
                width: metrics.tileWidth,
                direction: direction,
                translation: .init(x: 0, y: 0)
            )
            let satelliteFace = projectedFace(
                width: metrics.tileWidth,
                direction: opposite(direction),
                translation: offset,
                projectionNormal: normal
            )

            #expect(abs(centreFace.normal + metrics.gap - satelliteFace.normal) < tolerance)
            #expect(abs(centreFace.minimumTangent - satelliteFace.minimumTangent) < tolerance)
            #expect(abs(centreFace.maximumTangent - satelliteFace.maximumTangent) < tolerance)
        }
    }

    @Test(
        "The seven-cell honeycomb shares all twelve complete seams",
        arguments: referenceCanvases
    )
    func ringAndCentreShareTwelveFaces(
        canvas: (width: Double, height: Double)
    ) {
        let metrics = WatchHoneycombMetrics(
            canvasWidth: canvas.width,
            canvasHeight: canvas.height
        )
        let origins = [HoneycombMould.Point(x: 0, y: 0)]
            + HoneycombMould.FaceDirection.allCases.map(metrics.offset(for:))
        let vertexSets = origins.map { origin in
            HoneycombMould.vertices(forWidth: metrics.tileWidth).map { vertex in
                HoneycombMould.Point(
                    x: origin.x + vertex.x,
                    y: origin.y + vertex.y
                )
            }
        }
        let neighbourDistance = metrics.tileWidth + metrics.gap
        var adjacencyCount = 0

        for firstIndex in vertexSets.indices {
            for secondIndex in vertexSets.indices where secondIndex > firstIndex {
                guard abs(
                    distance(
                        from: origins[firstIndex],
                        to: origins[secondIndex]
                    ) - neighbourDistance
                ) < tolerance else { continue }

                adjacencyCount += 1
                let sharedVertexCount = vertexSets[firstIndex].filter { first in
                    vertexSets[secondIndex].contains { second in
                        distance(from: first, to: second) < tolerance
                    }
                }.count
                #expect(sharedVertexCount == 2)
            }
        }

        #expect(adjacencyCount == 12)
    }

    @Test(
        "The honeycomb deliberately overflows but every tile can pan to centre",
        arguments: referenceCanvases
    )
    func scrollCanvasMakesEveryCellReachable(
        canvas: (width: Double, height: Double)
    ) {
        let metrics = WatchHoneycombMetrics(
            canvasWidth: canvas.width,
            canvasHeight: canvas.height
        )
        var centres = [
            HoneycombMould.Point(x: metrics.centreX, y: metrics.centreY)
        ]
        centres += HoneycombMould.FaceDirection.allCases.map { direction in
            let offset = metrics.offset(for: direction)
            return HoneycombMould.Point(
                x: metrics.centreX + offset.x,
                y: metrics.centreY + offset.y
            )
        }

        #expect(metrics.clusterWidth > metrics.viewportWidth)
        #expect(metrics.clusterHeight > metrics.viewportHeight)
        #expect(
            abs(metrics.clusterWidth - 3 * metrics.tileWidth) < tolerance
        )
        #expect(
            abs(
                metrics.clusterHeight
                    - 5 * metrics.tileWidth / HoneycombMould.rootThree
            ) < tolerance
        )
        #expect(metrics.contentWidth > metrics.clusterWidth)
        #expect(metrics.contentHeight > metrics.clusterHeight)
        #expect(metrics.viewportTop >= 0)
        #expect(metrics.viewportTop + metrics.viewportHeight <= metrics.statusTop)

        let reachableMinimumX = metrics.viewportWidth / 2
        let reachableMaximumX = metrics.contentWidth - reachableMinimumX
        let reachableMinimumY = metrics.viewportHeight / 2
        let reachableMaximumY = metrics.contentHeight - reachableMinimumY
        for centre in centres {
            #expect(centre.x >= reachableMinimumX - tolerance)
            #expect(centre.x <= reachableMaximumX + tolerance)
            #expect(centre.y >= reachableMinimumY - tolerance)
            #expect(centre.y <= reachableMaximumY + tolerance)
        }
    }

    @Test("The reference layouts use regular sqrt(3)-to-2 hexagons")
    func referenceAspectRatiosAreRegular() {
        for canvas in Self.referenceCanvases {
            let metrics = WatchHoneycombMetrics(
                canvasWidth: canvas.width,
                canvasHeight: canvas.height
            )
            #expect(
                abs(
                    metrics.tileWidth / metrics.tileHeight
                        - HoneycombMould.rootThree / 2
                ) < tolerance
            )
        }
    }

    @Test("A transient zero-size SwiftUI layout produces harmless zero metrics")
    func zeroSizeLayoutIsHarmless() {
        let metrics = WatchHoneycombMetrics(canvasWidth: 0, canvasHeight: 0)

        #expect(metrics.canvasWidth == 0)
        #expect(metrics.canvasHeight == 0)
        #expect(metrics.tileWidth == 0)
        #expect(metrics.tileHeight == 0)
        #expect(metrics.satelliteWidth == 0)
        #expect(metrics.satelliteHeight == 0)
        #expect(metrics.centreWidth == 0)
        #expect(metrics.centreHeight == 0)
        #expect(metrics.gap == 0)
        #expect(metrics.contentWidth == 0)
        #expect(metrics.contentHeight == 0)
        #expect(metrics.viewportWidth == 0)
        #expect(metrics.viewportHeight == 0)
        for direction in HoneycombMould.FaceDirection.allCases {
            #expect(metrics.offset(for: direction) == .init(x: 0, y: 0))
        }
    }

    @Test("The extended launcher shares eighteen full seams and every cell can pan to centre",
          arguments: referenceCanvases)
    func extendedLauncherSlotsAndReachability(canvas: (width: Double, height: Double)) {
        let metrics = WatchHoneycombMetrics(canvasWidth: canvas.width, canvasHeight: canvas.height,
                                             includesSecondaryCells: true)
        let original = WatchHoneycombMetrics(canvasWidth: canvas.width, canvasHeight: canvas.height)
        #expect(metrics.tileWidth == original.tileWidth)
        #expect(metrics.tileHeight == original.tileHeight)
        #expect(metrics.viewportHeight == original.viewportHeight)
        let origins = WatchHoneycombMetrics.Position.allCases.map { metrics.offset(for: $0) }
        let vertices = origins.map { origin in
            HoneycombMould.vertices(forWidth: metrics.tileWidth).map {
                HoneycombMould.Point(x: $0.x + origin.x, y: $0.y + origin.y)
            }
        }
        var seams = 0
        for a in origins.indices {
            let x = metrics.centreX + origins[a].x
            let y = metrics.centreY + origins[a].y
            #expect(x >= metrics.viewportWidth / 2 - tolerance)
            #expect(x <= metrics.contentWidth - metrics.viewportWidth / 2 + tolerance)
            #expect(y >= metrics.viewportHeight / 2 - tolerance)
            #expect(y <= metrics.contentHeight - metrics.viewportHeight / 2 + tolerance)
            for b in origins.indices where b > a {
                guard abs(distance(from: origins[a], to: origins[b]) - metrics.tileWidth) < tolerance else { continue }
                seams += 1
                #expect(vertices[a].filter { av in vertices[b].contains {
                    distance(from: av, to: $0) < tolerance
                }}.count == 2)
            }
        }
        #expect(seams == 18)
        #expect(origins.count == 10)
    }

    private func projectedFace(
        width: Double,
        direction: HoneycombMould.FaceDirection,
        translation: HoneycombMould.Point,
        projectionNormal: HoneycombMould.Point? = nil
    ) -> (normal: Double, minimumTangent: Double, maximumTangent: Double) {
        let vertices = HoneycombMould.vertices(forWidth: width)
        let indices = faceVertexIndices(direction)
        let normal = projectionNormal ?? HoneycombMould.normal(for: direction)
        let tangent = HoneycombMould.Point(x: -normal.y, y: normal.x)
        let points = [vertices[indices.0], vertices[indices.1]].map {
            HoneycombMould.Point(
                x: $0.x + translation.x,
                y: $0.y + translation.y
            )
        }
        let normalValues = points.map { $0.x * normal.x + $0.y * normal.y }
        let tangentValues = points.map { $0.x * tangent.x + $0.y * tangent.y }
        return (
            normal: normalValues.reduce(0, +) / 2,
            minimumTangent: tangentValues.min()!,
            maximumTangent: tangentValues.max()!
        )
    }

    private func faceVertexIndices(
        _ direction: HoneycombMould.FaceDirection
    ) -> (Int, Int) {
        switch direction {
        case .trailing: (1, 2)
        case .bottomTrailing: (2, 3)
        case .bottomLeading: (3, 4)
        case .leading: (4, 5)
        case .topLeading: (5, 0)
        case .topTrailing: (0, 1)
        }
    }

    private func opposite(
        _ direction: HoneycombMould.FaceDirection
    ) -> HoneycombMould.FaceDirection {
        switch direction {
        case .trailing: .leading
        case .bottomTrailing: .topLeading
        case .bottomLeading: .topTrailing
        case .leading: .trailing
        case .topLeading: .bottomTrailing
        case .topTrailing: .bottomLeading
        }
    }

    private func distance(
        from start: HoneycombMould.Point,
        to end: HoneycombMould.Point
    ) -> Double {
        let dx = end.x - start.x
        let dy = end.y - start.y
        return (dx * dx + dy * dy).squareRoot()
    }
}
