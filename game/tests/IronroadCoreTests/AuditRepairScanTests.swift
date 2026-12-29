import Foundation
import Testing

/// Guards for four repairs from the 3 October audit that a rendered text test
/// cannot see, because each is about a picture or an edge: the panel's fade (F06),
/// the icon on each inbox level tile (F13), the bar behind a skill tile's progress
/// (F18) and the item collection's pictures (F46). Source scans, because the Core test target cannot render SwiftUI.
/// The last test runs every check against the code the audit photographed.
@Suite("Audit repairs")
struct AuditRepairScanTests {
    /// The panel masks its page with the edge fade, and only the bag is exempt.
    static func fadesThePage(_ panel: String) -> Bool {
        SwiftCallChain.calls(named: "content", in: panel).contains { page in
            page.expression.filter { !$0.isWhitespace }
                .contains(".mask{ifdisplayed==.bag{Rectangle()}else{PhonePanelViewportFade()}}")
        }
    }

    /// An inbox row draws level tiles, and each tile the icon of its own skill.
    static func drawsEachSkillsIcon(_ inbox: String) -> Bool {
        let tiles = declaration("PhoneNotificationLevelTiles", in: inbox)
        return SwiftCallChain.calls(named: "PhoneNotificationLevelTiles", in: inbox)
            .contains { $0.arguments == "gains: gains" }
            && SwiftCallChain.calls(named: "SkillIcon", in: tiles).map(\.arguments) == ["skill: skill"]
            && String(decoding: SwiftLiteralMask.mask(tiles), as: UTF8.self).contains("let skill = gain.subject.skill")
    }

    /// The empty part of a progress bar is drawn whatever the skill's state.
    static func alwaysDrawsTheTrack(_ component: String) -> Bool {
        declaration("SkillProgressBar", in: component).filter { !$0.isWhitespace }
            .contains("ZStack(alignment:.leading){Rectangle().fill(isDecaying?IronroadStyle.rustTrack:track)")
    }

    /// A grid tile asks for the lighter track: the page's own is nearly the
    /// colour of the stone, so the bar would still look like a loose dot.
    static func tileShowsItsTrack(_ grid: String) -> Bool {
        // `SkillProgressBar.tileTrack` is the name too, but not a bar.
        let bars = SwiftCallChain.calls(named: "SkillProgressBar", in: grid).filter { !$0.arguments.isEmpty }
        return !bars.isEmpty && bars.allSatisfy { $0.arguments.contains("track: SkillProgressBar.tileTrack") }
    }

    /// `ItemArtwork` knows which picture an item has. An entry's own asset name
    /// does not, which left the Barbell and most other tiles blank.
    static func drawsItemArtwork(_ collection: String) -> Bool {
        SwiftCallChain.calls(named: "ItemArtwork", in: declaration("PhoneItemLogArt", in: collection))
            .contains { $0.arguments.hasPrefix("itemID:") }
            && !SwiftCallChain.calls(named: "Image", in: collection).contains { $0.arguments == "entry.assetName" }
    }

    /// A top-level struct's source, or "" if it is gone.
    private static func declaration(_ name: String, in source: String) -> String {
        let lines = source.components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { $0.contains("struct \(name):") }) else { return "" }
        let end = lines[start...].firstIndex { $0.hasPrefix("}") } ?? lines.count
        return lines[start..<end].joined(separator: "\n")
    }

    @Test("F06: headings fade out at the panel's edge instead of being cut in half")
    func panelFadesThePage() throws {
        #expect(Self.fadesThePage(try SwiftLiteralMask.source("app/sources/iOS/WorldMap/PhoneShellOverlay.swift")))
    }

    @Test("F13: an inbox row for several skills shows each skill's icon, not the first one's")
    func inboxTilesShowTheirOwnSkill() throws {
        #expect(Self.drawsEachSkillsIcon(try SwiftLiteralMask.source("app/sources/iOS/PhoneNotificationOverlay.swift")))
    }

    @Test("F18: a skill tile shows the whole bar, so a level just begun is not a stray dot")
    func skillTilesShowTheWholeBar() throws {
        #expect(Self.alwaysDrawsTheTrack(try SwiftLiteralMask.source("app/sources/Shared/PixelIcon.swift")))
        #expect(Self.tileShowsItsTrack(try SwiftLiteralMask.source("app/sources/iOS/PhoneSkillGridScreen.swift")))
        #expect(Self.tileShowsItsTrack(try SwiftLiteralMask.source("app/sources/iOS/Pad/PadSkillsPage.swift")))
    }

    @Test("F46: a collection tile takes its picture from ItemArtwork")
    func collectionTilesUseItemArtwork() throws {
        #expect(Self.drawsItemArtwork(try SwiftLiteralMask.source("app/sources/iOS/PhoneItemLogScreen.swift")))
    }

    @Test("every check rejects the code the audit photographed")
    func checksRejectTheAuditedCode() {
        #expect(!Self.fadesThePage("""
            content(displayed)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .environment(\\.isPhoneShellOverlay, true)
            """))
        #expect(!Self.drawsEachSkillsIcon("""
            HStack(spacing: 12) {
                PhoneOutcomeIcon(token: copy.icon).frame(width: 40, height: 40)
            }
            """))
        #expect(!Self.alwaysDrawsTheTrack("""
            struct SkillProgressBar: View {
                var body: some View {
                    ZStack(alignment: .leading) {
                        if showsTrack {
                            Rectangle().fill(isDecaying ? IronroadStyle.rustTrack : IronroadStyle.inset)
                        }
                    }
                }
            }
            """))
        #expect(!Self.tileShowsItsTrack("""
            SkillProgressBar(progress: snapshot.progress, isDecaying: snapshot.isDecaying,
                             height: Layout.barHeight, showsTrack: snapshot.isDecaying)
            """))
        #expect(!Self.drawsItemArtwork("""
            struct PhoneItemLogArt: View {
                let entry: ItemLogEntryPayload

                var body: some View {
                    Group {
                        if let petSkill = ItemLogCatalogue.slot(withID: entry.id)?.petSkill {
                            SkillIcon(skill: petSkill)
                        } else {
                            Image(entry.assetName).resizable().scaledToFit().padding(6)
                        }
                    }
                }
            }
            """))
    }
}
