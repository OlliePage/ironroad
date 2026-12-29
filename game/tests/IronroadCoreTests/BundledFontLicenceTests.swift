import Foundation
import Testing

/// Audit 3 Oct 2026, F50: the house face shipped in TestFlight builds while
/// its own notes said it was for the local prototype only. Every font file
/// in `app/sources/Shared/Fonts` (the folder XcodeGen bundles into the apps) now
/// has a section in that folder's `README.md` naming the file, its status
/// and its licence, so a face cannot ship without its terms written down.
///
/// A section starts at a `## ` heading and is expected to hold the lines
/// ``File: `<name>` ``, `Status: …` and `Licence: …`.
@Suite("Bundled font licences")
struct BundledFontLicenceTests {
    static let fontsDirectory = "app/sources/Shared/Fonts"
    static let fontExtensions: Set<String> = ["ttf", "otf", "ttc", "woff", "woff2"]

    struct Section: Equatable {
        var files: [String] = []
        var hasStatus = false
        var hasLicence = false
    }

    /// The README's `## ` sections, in order.
    static func sections(in readme: String) -> [Section] {
        var sections: [Section] = []
        for raw in readme.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("## ") {
                sections.append(Section())
                continue
            }
            guard !sections.isEmpty else { continue }
            if line.hasPrefix("File:") {
                let name = line.dropFirst("File:".count)
                    .trimmingCharacters(in: .whitespaces)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "`"))
                sections[sections.count - 1].files.append(name)
            } else if line.hasPrefix("Status:"), line.count > "Status:".count {
                sections[sections.count - 1].hasStatus = true
            } else if line.hasPrefix("Licence:"), line.count > "Licence:".count {
                sections[sections.count - 1].hasLicence = true
            }
        }
        return sections
    }

    @Test("Every bundled font has a README section with its file, status and licence")
    func everyFontIsDocumented() throws {
        let directory = SwiftLiteralMask.repositoryRoot.appendingPathComponent(Self.fontsDirectory)
        let fonts = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { Self.fontExtensions.contains(URL(fileURLWithPath: $0).pathExtension.lowercased()) }
            .sorted()
        // A wrong path would otherwise pass vacuously.
        #expect(fonts.contains("runescape_uf.ttf"), "the house face is missing from \(Self.fontsDirectory)")

        let readme = try String(contentsOf: directory.appendingPathComponent("README.md"), encoding: .utf8)
        let sections = Self.sections(in: readme)
        for font in fonts {
            let section = sections.first { $0.files.contains(font) }
            #expect(section != nil, "\(Self.fontsDirectory)/\(font) has no `File: \(font)` section in README.md")
            #expect(section?.hasStatus == true, "\(font)'s README section has no `Status:` line")
            #expect(section?.hasLicence == true, "\(font)'s README section has no `Licence:` line")
        }
    }

    @Test("The README reader finds files, statuses and licences per section")
    func readerShape() {
        let readme = """
            # Fonts

            File: `ignored.ttf`

            ## One

            File: `one.ttf`
            Status: in use.
            Licence: OFL.

            ## Two

            File: `two.ttf`
            Status:
            """
        #expect(Self.sections(in: readme) == [
            Section(files: ["one.ttf"], hasStatus: true, hasLicence: true),
            Section(files: ["two.ttf"], hasStatus: false, hasLicence: false),
        ])
    }
}
