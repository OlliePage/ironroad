import IronroadCore
import SwiftUI

/// The small sign for a kind of place, dot by dot like the house face, 11 dots each way.
struct RouteGlyph: Shape {
    let rows: [String]

    func path(in rect: CGRect) -> Path {
        let dot = min(rect.width, rect.height) / 11
        let left = rect.midX - 5.5 * dot, top = rect.midY - 5.5 * dot
        return Path { path in
            for (down, row) in rows.enumerated() {
                for (across, mark) in row.enumerated() where mark == "#" {
                    path.addRect(CGRect(x: left + CGFloat(across) * dot, y: top + CGFloat(down) * dot, width: dot, height: dot))
                }
            }
        }
    }

    /// A plain stop on the road has none.
    init?(_ kind: JourneyNodeKind) {
        switch kind {
        case .waypoint: return nil
        case .campfire: self = .flame
        case .merchant: self = .stall
        case .treasure: self = .chest
        case .event: self = .stones
        case .boss: self = .crown
        case .den: self = .paw
        case .gather: self = .leaf
        }
    }

    private init(_ drawing: String) { rows = drawing.split(separator: "\n").map(String.init) }

    static let flame = RouteGlyph("""
        .....#.....
        ....##.....
        ....###..#.
        ...####.##.
        .#.####.##.
        .#########.
        .####.####.
        .###...###.
        .###...###.
        ..###.###..
        ...#####...
        """)
    static let sack = RouteGlyph("""
        ...#...#...
        ....###....
        ....###....
        ...#####...
        ..#######..
        .##.######.
        .#.#######.
        .#.#######.
        .#########.
        ..#######..
        ...........
        """)
    static let lock = RouteGlyph("""
        ...#####...
        ..##...##..
        ..#.....#..
        ..#.....#..
        .#########.
        .#########.
        .####.####.
        .####.####.
        .#########.
        .#########.
        ...........
        """)
    static let unlocked = RouteGlyph("""
        ...####....
        ..##..##...
        ..#....#...
        .......#...
        .#########.
        .#########.
        .####.####.
        .####.####.
        .#########.
        .#########.
        ...........
        """)
    static let skull = RouteGlyph("""
        ..#######..
        .#########.
        ###########
        ##...#...##
        ##...#...##
        ###.###.###
        .####.####.
        ..#######..
        ...#.#.#...
        ...#####...
        ...........
        """)
    private static let stall = RouteGlyph("""
        .#########.
        ###.###.###
        ###.###.###
        ###.###.###
        .#..#.#..#.
        .#.......#.
        .#########.
        .#########.
        .#.......#.
        .#.......#.
        .#.......#.
        """)
    private static let chest = RouteGlyph("""
        ...........
        ..#######..
        .#########.
        .#########.
        ...........
        .####.####.
        .###...###.
        .####.####.
        .#########.
        .#########.
        ...........
        """)
    private static let stones = RouteGlyph("""
        ....###....
        ...#####...
        ....###....
        ...........
        ..######...
        .########..
        ..#######..
        ...........
        .#########.
        ###########
        .#########.
        """)
    private static let crown = RouteGlyph("""
        .....#.....
        #...###...#
        ##...#...##
        ###.###.###
        ###########
        ###########
        ###########
        .#########.
        ...........
        .#########.
        .#########.
        """)
    private static let paw = RouteGlyph("""
        ...#...#...
        ..##...##..
        ..##...##..
        #..#...#..#
        ##.......##
        ##..###..##
        ...#####...
        ..#######..
        ..#######..
        ..###.###..
        ...........
        """)
    private static let leaf = RouteGlyph("""
        ........###
        .....######
        ...####.##.
        ..####.###.
        ..###.####.
        .###.####..
        .##.#####..
        .#.#####...
        ..####.....
        .#.........
        #..........
        """)
}
