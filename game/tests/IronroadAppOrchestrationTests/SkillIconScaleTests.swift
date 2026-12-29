// CoreGraphics and ImageIO exist only on Apple platforms; the Linux
// toolchain that builds the server tests has neither.
#if canImport(CoreGraphics) && canImport(ImageIO)
import CoreGraphics
import Foundation
import ImageIO
import IronroadCore
import Testing

/// Guards `Skill.iconScale` in `app/sources/Shared/SkillIcon.swift`. That file is
/// compiled by the Xcode targets, not SwiftPM, so the table is read back out
/// of its source and checked against the committed 256x256 PNGs. Adding or
/// redrawing an icon without updating the table fails here.
@Suite("Skill icon scale")
struct SkillIconScaleTests {
    struct Measure {
        let area: Int
        let longestSide: Int
    }

    static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static func measure(_ skill: Skill) throws -> Measure {
        let name = "Skill" + skill.rawValue.prefix(1).uppercased() + skill.rawValue.dropFirst()
        let url = repoRoot.appendingPathComponent(
            "app/sources/Shared/SkillIcons.xcassets/\(name).imageset/\(name).png")
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil), "missing \(url.path)")
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var area = 0, minX = width, maxX = -1, minY = height, maxY = -1
        for y in 0..<height {
            for x in 0..<width where pixels[(y * width + x) * 4 + 3] > 0 {
                area += 1
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        #expect(width == 256 && height == 256, "\(name) is not 256x256")
        return Measure(area: area, longestSide: max(maxX - minX + 1, maxY - minY + 1))
    }

    static func swiftTable() throws -> [Skill: Double] {
        let url = repoRoot.appendingPathComponent("app/sources/Shared/SkillIcon.swift")
        let text = try String(contentsOf: url, encoding: .utf8)
        let block = try #require(text.range(of: "var iconScale: CGFloat {"), "Skill.iconScale is missing")
        let body = text[block.upperBound...]
        var table: [Skill: Double] = [:]
        for line in body.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "}" { break }
            guard trimmed.hasPrefix("case ."), let colon = trimmed.firstIndex(of: ":") else { continue }
            let name = trimmed[trimmed.index(trimmed.startIndex, offsetBy: 6)..<colon]
            let value = trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if let skill = Skill(rawValue: String(name)), let number = Double(value) {
                table[skill] = number
            }
        }
        return table
    }

    @Test("Table matches the rule applied to the committed PNGs, and equalises drawn area")
    func tableMatchesRule() throws {
        let table = try Self.swiftTable()
        let reference = try Self.measure(.flexibility)
        #expect(table[.flexibility] == 1.0)
        for skill in Skill.allCases {
            let measured = try Self.measure(skill)
            let uncapped = (Double(reference.area) / Double(measured.area)).squareRoot()
            let cap = 256.0 / Double(measured.longestSide)
            let expected = min(uncapped, cap)
            let actual = try #require(table[skill], "no scale for \(skill)")
            #expect(abs(actual - expected) <= 0.01,
                    "\(skill): table \(actual), rule \(expected)")
            if uncapped <= cap {
                let drawn = Double(measured.area) * actual * actual
                #expect(abs(drawn / Double(reference.area) - 1) <= 0.03,
                        "\(skill): drawn area off Flexibility by more than 3%")
            } else {
                let fill = Double(measured.longestSide) * actual
                #expect(abs(fill - 256) <= 256 * 0.01 + 1,
                        "\(skill): capped icon does not fill its canvas")
            }
        }
    }
}

#endif
