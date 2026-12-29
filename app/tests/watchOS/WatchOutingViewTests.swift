import Foundation
import ImageIO
import IronroadCore
import SwiftUI
import Testing
@testable import Ironroad

@MainActor
@Suite("Watch outings: what is shown")
struct WatchOutingViewTests {
    /// The width between the page's own margins on a 40 mm and a 46 mm Watch.
    private nonisolated static let widths: [CGFloat] = [154, 200]
    private static let found = Date(timeIntervalSince1970: 1_791_270_900)

    private static func panel(_ state: WatchOutingPanelState, isAsking: Bool = false) -> some View {
        WatchOutingPanel(state: state, isAsking: isAsking) {}
    }

    private static func row(_ activity: ActivityType, _ reason: WatchOutingWait?) -> WatchOutingRow {
        .init(id: activity.rawValue, activity: activity, endedAt: found, reason: reason)
    }

    @Test("Each state of the panel, the four reasons and the foot line fit both sizes", arguments: widths)
    func pictures(width: CGFloat) throws {
        let ask = try picture("panel-ask", width) { Self.panel(.ask) }
        let asking = try picture("panel-asking", width) { Self.panel(.ask, isAsking: true) }
        #expect(ask != asking)
        try picture("panel-looking", width) { Self.panel(.looking(lastFound: Self.found)) }
        try picture("panel-looking-none", width) { Self.panel(.looking(lastFound: nil)) }
        try picture("panel-switch-off", width) { Self.panel(.offOnPhone) }
        try picture("panel-changes-off", width) { Self.panel(.changesOff) }
        try picture("panel-not-known", width) { Self.panel(.notKnown) }
        try picture("panel-not-possible", width) { Self.panel(.notPossible) }
        try picture("kept-rows", width) {
            WatchOutingKeptRows(rows: [
                Self.row(.running, .noSignal), Self.row(.stairClimbing, .serverBusy), Self.row(.walking, .needsKey), Self.row(.hiking, .notPossible),
                Self.row(.cycling, nil),
            ])
        }
        try picture("foot-line", width) { WatchOutingFootLine() }
    }

    @Test("Times say the day as well, because a kept outing can be days old")
    func times() {
        let text = WatchOutingTime.text(Self.found)
        #expect(text.contains("6") && text.contains("15"))
        #expect(text.hasSuffix(" at " + Self.found.formatted(date: .omitted, time: .shortened)))
    }

    /// Draws the page's column as wide as the Watch gives it, saves the picture
    /// for a person to look at, and checks that nothing pushed it wider.
    @discardableResult
    private func picture(_ name: String, _ width: CGFloat, @ViewBuilder _ content: () -> some View) throws -> Data {
        let column = VStack(alignment: .leading, spacing: 8) { content() }
            .frame(width: width).padding(4).background(.black)
        let renderer = ImageRenderer(content: column)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        #expect(image.width == Int((width + 8) * 2))
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("watch-outing-pictures")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("\(name)-\(Int(width)).png")
        let destination = try #require(CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        let data = try Data(contentsOf: file)
        Attachment.record(data, named: file.lastPathComponent)
        return data
    }
}
