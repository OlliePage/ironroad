import Foundation
import IronroadCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// The shell owns resource visibility; a destination cannot omit one fact.
struct ShellChrome: Equatable {
    enum Fact: String, CaseIterable, Sendable {
        case hitpoints, powerLevel, energy, kinetics
    }

    enum Capsule: Equatable {
        case hidden
        case notConnected
        case facts([Fact])
    }

    let capsule: Capsule

    init(destination: ShellDestination?, inFight: Bool, isConnected: Bool) {
        capsule = inFight ? .hidden : isConnected ? .facts(Fact.allCases) : .notConnected
    }

    static func reading(_ fact: Fact, hitPoints: Int?, powerLevel: Int,
                        energyBalance: Int?, kinetics: Int64?) -> String {
        switch fact {
        case .hitpoints: hitPoints.map(CountFormat.whole) ?? "—"
        case .powerLevel: CountFormat.whole(powerLevel)
        case .energy: energyBalance.map { ($0 < 0 ? "-" : "") + CountFormat.whole($0) } ?? "—"
        case .kinetics: kinetics.map { ($0 < 0 ? "-" : "") + CountFormat.whole($0) } ?? "—"
        }
    }

    static let fadeBandHeight: CGFloat = 4
    static let fadeBandOpacities = [0.8, 0.55, 0.3, 0.1]
    static var fadeHeight: CGFloat { fadeBandHeight * CGFloat(fadeBandOpacities.count) }
}

/// Fractions of the available travel preserve placement across phone sizes.
/// The pill's full rectangle, rather than its centre, stays inside the well.
struct FloatingResourcePosition: Equatable {
    let horizontal: Double
    let vertical: Double

    init(horizontal: Double = 0.5, vertical: Double = 1) {
        self.horizontal = horizontal.isFinite ? min(1, max(0, horizontal)) : 0.5
        self.vertical = vertical.isFinite ? min(1, max(0, vertical)) : 1
    }

    init(center: CGPoint, in well: CGRect, size: CGSize) {
        let width = min(max(0, size.width), max(0, well.width))
        let height = min(max(0, size.height), max(0, well.height))
        let travelX = well.width - width
        let travelY = well.height - height
        self.init(horizontal: travelX > 0 ? Double((center.x - well.minX - width / 2) / travelX) : 0.5,
                  vertical: travelY > 0 ? Double((center.y - well.minY - height / 2) / travelY) : 1)
    }

    func frame(in well: CGRect, size: CGSize) -> CGRect {
        let width = min(max(0, size.width), max(0, well.width))
        let height = min(max(0, size.height), max(0, well.height))
        return CGRect(x: well.minX + (well.width - width) * horizontal,
                      y: well.minY + (well.height - height) * vertical,
                      width: width, height: height)
    }

    static func guidePanel(in panel: CGRect, liveBar: CGRect?, pill: CGRect?) -> CGRect {
        var area = panel
        for bar in [liveBar, pill].compactMap({ $0 }) where area.intersects(bar) {
            if bar.midY < area.midY {
                let bottom = area.maxY
                area.origin.y = min(bottom, bar.maxY + 6)
                area.size.height = bottom - area.minY
            } else {
                area.size.height = max(0, bar.minY - 6 - area.minY)
            }
        }
        return area
    }

    static func guideFrame(anchor: CGRect?, size: CGSize, in well: CGRect) -> CGRect {
        let width = min(size.width, well.width)
        let height = min(size.height, well.height)
        let centred = CGRect(x: well.midX - width / 2, y: well.midY - height / 2, width: width, height: height)
        guard let anchor else { return centred }
        let below = anchor.maxY + 8
        let above = anchor.minY - height - 8
        guard below + height <= well.maxY || above >= well.minY else { return centred }
        let y = below + height <= well.maxY ? below : above
        return CGRect(x: min(max(well.minX, anchor.midX - width / 2), well.maxX - width),
                      y: min(max(well.minY, y), well.maxY - height), width: width, height: height)
    }
}
