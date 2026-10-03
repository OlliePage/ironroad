@testable import Ironroad
import IronroadCore
import SwiftUI
import Testing

@Suite("Connected phone panel")
@MainActor
struct PhoneShellLayoutTests {
    @Test("The outline contains the tab, connecting neck and panel on either rail", arguments: [true, false])
    func joinedOutline(_ top: Bool) {
        let size = CGSize(width: 390, height: 740)
        let tab = CGRect(x: 104, y: top ? 6 : 660, width: 88, height: 68)
        let panel = CGRect(x: 18, y: 87, width: 354, height: 560)
        let shape = PhoneConnectedPanelShape(source: tab, panel: panel, fromTop: top)
        let path = shape.path(in: CGRect(origin: .zero, size: size))
        #expect(path.contains(CGPoint(x: tab.midX, y: tab.midY)))
        #expect(path.contains(CGPoint(x: panel.midX, y: panel.midY)))
        #expect(path.contains(CGPoint(x: tab.midX, y: top ? 80 : 652)))
        #expect(!path.contains(CGPoint(x: 2, y: panel.midY)))
    }

    @Test("The well preserves both rails on different phones and expands for a fight", arguments: [CGSize(width: 375, height: 650), CGSize(width: 402, height: 756)])
    func wellBounds(_ size: CGSize) {
        let normal = PhoneShellOverlayLayout.wellFrame(in: size, inFight: false)
        let fight = PhoneShellOverlayLayout.wellFrame(in: size, inFight: true)
        #expect(normal.maxY <= size.height - PhoneShellOverlayLayout.bottomRailHeight)
        #expect(normal.minY >= PhoneShellOverlayLayout.topRailHeight)
        #expect(fight.minY == 0)
        #expect(fight.height > normal.height)
        #expect(fight.maxY == normal.maxY)
    }

    @Test("The approved parchment is bundled in the iPhone app")
    func bundledMap() {
        #expect(UIImage(named: "WorldMapParchment") != nil)
    }
}

/// App audit F39: receipt tiles shrank and truncated skill names to fit the
/// XP beside them. `TileLabel` puts the name above the value; these check
/// that both then fit the narrowest tile's text column whole.
@Suite("Receipt tile label fits")
@MainActor
struct TileLabelFitTests {
    @Test("Every skill name fits the narrowest tile on one line, unshrunk")
    func everySkillNameFits() throws {
        // The name is in the house face (audit R1), so it is measured in it.
        let face = try #require(IronroadStyle.runeScapeFontName)
        let font = try #require(UIFont(name: face, size: TileLabelMetrics.nameFontSize))
        for skill in Skill.allCases {
            let name = skill.displayName.uppercased() as NSString
            let width = name.size(withAttributes: [.font: font, .kern: TileLabelMetrics.nameTracking]).width
            #expect(width <= TileLabelMetrics.minimumTextWidth,
                    "\(name) needs \(width)pt of \(TileLabelMetrics.minimumTextWidth)pt")
        }
    }

    @Test("A six-figure award fits under the name at default and large text")
    func sixFigureAwardFits() throws {
        for size in [DynamicTypeSize.large, .xxxLarge] {
            let renderer = ImageRenderer(content: XPAmount(xp: 227_016.8, size: .tile)
                .environment(\.dynamicTypeSize, size))
            renderer.scale = 1
            let image = try #require(renderer.uiImage)
            #expect(image.size.width <= TileLabelMetrics.minimumTextWidth,
                    "+227,017 needs \(image.size.width)pt at \(size)")
        }
    }
}

/// The shell's one chrome contract (audit root R5): every destination reads
/// its capsule from `ShellChrome`, so these iterate all of them.
@Suite("Shell chrome")
@MainActor
struct ShellChromeTests {
    private static let everyPlace: [ShellDestination?] = [nil] + ShellDestination.allCases.map(Optional.some)

    @Test("Connected, every destination shows the four facts, less only Ollie's recorded rulings")
    func connectedFacts() {
        for destination in Self.everyPlace {
            let chrome = ShellChrome(destination: destination, inFight: false, isConnected: true)
            switch destination {
            case .skills:
                #expect(chrome.capsule == .hidden)
                #expect(chrome.reservedHeight == 0)
            case .wornEquipment:
                #expect(chrome.capsule == .facts([.hitpoints, .energy, .kinetics]))
            default:
                #expect(chrome.capsule == .facts(ShellChrome.Fact.allCases),
                        "\(String(describing: destination)) decides its own capsule")
                #expect(chrome.reservedHeight == ShellChrome.capsuleHeight)
            }
        }
        // A new exception needs Ollie's ruling, recorded beside the others.
        #expect(Set(ShellChrome.omittedFacts.keys) == [.skills, .wornEquipment])
    }

    @Test("Unconnected, every capsule shows one not-connected label and never a dash")
    func notConnected() {
        for destination in Self.everyPlace {
            let chrome = ShellChrome(destination: destination, inFight: false, isConnected: false)
            if ShellChrome.facts(for: destination).isEmpty {
                #expect(chrome.capsule == .hidden)
            } else {
                #expect(chrome.capsule == .notConnected, "\(String(describing: destination))")
                #expect(chrome.reservedHeight == ShellChrome.capsuleHeight)
            }
            if case .facts = chrome.capsule {
                Issue.record("\(String(describing: destination)) shows readings while unconnected")
            }
        }
        #expect(!ShellChrome.notConnectedLabel.contains(ShellChrome.unreadValue))
        #expect(!ShellChrome.notConnectedLabel.contains("-"))
    }

    @Test("A fight hides the capsule everywhere and gives its room back to the well")
    func fightHidesCapsule() {
        for destination in Self.everyPlace {
            for connected in [true, false] {
                let chrome = ShellChrome(destination: destination, inFight: true, isConnected: connected)
                #expect(chrome.capsule == .hidden)
                #expect(chrome.reservedHeight == 0)
            }
        }
    }

    @Test("Readings show the server's numbers, and the placeholder only for an unanswered fact")
    func readings() {
        #expect(ShellChrome.reading(.hitpoints, hitPoints: 84, powerLevel: 49, energyBalance: 0, kinetics: 2_547) == "84")
        #expect(ShellChrome.reading(.powerLevel, hitPoints: nil, powerLevel: 49, energyBalance: nil, kinetics: nil) == "49")
        #expect(ShellChrome.reading(.energy, hitPoints: nil, powerLevel: 1, energyBalance: 0, kinetics: nil) == "0")
        #expect(ShellChrome.reading(.kinetics, hitPoints: nil, powerLevel: 1, energyBalance: nil, kinetics: 2_547) == "2547")
        for fact in ShellChrome.Fact.allCases where fact != .powerLevel {
            #expect(ShellChrome.reading(fact, hitPoints: nil, powerLevel: 1, energyBalance: nil, kinetics: nil)
                    == ShellChrome.unreadValue)
        }
    }

    @Test("The panel fades its bottom edge everywhere but the fight's one-row Bag")
    func viewportFade() {
        for destination in Self.everyPlace {
            let fade = ShellChrome.viewportFade(for: destination)
            #expect(fade == (destination == .bag ? 0 : ShellChrome.fadeHeight))
        }
        #expect(ShellChrome.fadeHeight >= 12)
        #expect(ShellChrome.fadeBandOpacities == ShellChrome.fadeBandOpacities.sorted(by: >))
    }
}
