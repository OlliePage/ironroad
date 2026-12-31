import Foundation
import IronroadCore
#if canImport(FoundationModels)
import FoundationModels

/// The inn bet needs a specific payoff, so its two details are constrained.
@available(iOS 26, macOS 26, *)
@Generable private enum InnJob { case washingPots, peelingSpuds, polishingSpoons, scrubbingFloors }
@available(iOS 26, macOS 26, *)
@Generable private enum InnShift { case tillDawn, allWeek, tillFriday, tonight }
@available(iOS 26, macOS 26, *)
@Generable private struct InnForfeit {
    var job: InnJob
    var shift: InnShift

    var line: String {
        let chore = switch job {
        case .washingPots: "washing pots"
        case .peelingSpuds: "peeling spuds"
        case .polishingSpoons: "polishing spoons"
        case .scrubbingFloors: "scrubbing floors"
        }
        let when = switch shift {
        case .tillDawn: "till dawn"
        case .allWeek: "all week"
        case .tillFriday: "till Friday"
        case .tonight: "tonight"
        }
        return "I told them you couldn’t do it twice. I’m \(chore) \(when)."
    }
}

#endif

enum RookLocalVoice {
    static func prepare(_ beat: RookAside.Beat, ideaIndex: Int?) async -> String? {
        if let scene = RookQuip(beat), let ideaIndex {
            return await scene.write(index: ideaIndex)
        }
        #if canImport(FoundationModels)
        guard beat == .inn, #available(iOS 26, macOS 26, *), !Task.isCancelled,
              case .available = SystemLanguageModel.default.availability else { return nil }
        let session = LanguageModelSession(model: .default, instructions: """
            Rook is a proud rival in a village training yard. His own vanity is the joke.
            """)
        do {
            let result = try await session.respond(to: """
                He told everyone at the inn his opponent couldn’t do it twice.
                They did. The cook is short of help after a feast. What job is Rook stuck doing?
                """, generating: InnForfeit.self)
            return result.content.line
        } catch { return nil }
        #else
        return nil
        #endif
    }
}

extension RookQuip {
    init?(_ beat: RookAside.Beat) {
        switch beat {
        case .record: self = .record
        case .ahead: self = .ahead
        case .behind: self = .behind
        case .level: self = .level
        default: return nil
        }
    }
}

/// The game speaks the outcome. The writer gets a fictional mishap and
/// supplies only the second sentence. No names, numbers or player text.
enum RookQuip: String, CaseIterable, Sendable {
    case record, ahead, behind, level

    var fact: String {
        switch self {
        case .record: "A personal best."
        case .ahead: "That set’s yours."
        case .behind: "Mine by a rep."
        case .level: "A draw."
        }
    }

    /// The authored line is ready before the first token. Keep the object
    /// beside its line so the prompt and the check cannot drift apart.
    var ideas: [(object: String, line: String)] {
        switch self {
        case .record:
            [("pen", "My best pen has earned a rest"), ("page", "My notebook needs a bigger page"),
             ("ink", "I saved the gold ink for this"), ("quill", "My quill just asked for a holiday"),
             ("book", "I’ll need a bigger book"), ("pen", "I’m down to my last pen")]
        case .ahead:
            [("speech", "I hid my speech under the table"), ("napkin", "My speech makes a fine napkin"),
             ("toast", "My victory toast has gone cold"), ("hat", "I’ve hidden my speech in my hat"),
             ("boat", "I folded my speech into a boat"), ("speech", "My speech will wrap the fish")]
        case .behind:
            [("band", "I hired a band for myself"), ("crown", "I ordered a very modest crown"),
             ("parade", "I shall demand a small parade"), ("inn", "I booked the whole inn"),
             ("speech", "My speech will last till dawn"), ("pie", "I baked myself a victory pie")]
        case .level:
            [("pie", "I have to share my pie"), ("crown", "I only ordered one crown"),
             ("pie", "My pie needs cutting in half"), ("chair", "I only brought one chair"),
             ("spoon", "I need another spoon"), ("name", "My speech needs another name")]
        }
    }

    func write(index: Int) async -> String? {
        guard let text = await draft(index: index), !Task.isCancelled else { return nil }
        return checked(text, index: index)
    }

    /// Only the inn's vocabulary is permitted, including the object of
    /// this particular joke. Reject the entire reply on any mismatch.
    private static let vocabulary = Set("""
        i my me myself the a an it its is was be for on at of to in by from off as into out over up now
        then just only quite rather even already still finally again simply really merely absolutely
        entirely hardly actually ever certainly properly most surely indeed nearly yet when so that has
        have had got been can could may might must shall should will would need needs needed ought
        seems looks like gone run did and with without under beneath behind above until till
        before after since here there new own another spare last first single half all whole i’ve i’m
        i’ll i’d it’s that’s there’s one enough little bit more too much best better bigger longer good
        proper fine grand full fresh small dry cold long short poor old well very pen notebook page ink
        book quill rest holiday writing pages space paper room ran deserves earned gave ghost broke
        tired retired stopped working filled break inkpot this positively scribbling keep keeps
        spilling thoughts taking having taken brimming tucked napkin fish wrap wrapping used useful
        scrapped boat hat hid serves folded sitting cupboard dinner plate cutlery instead brass band
        called hired decided play tune insisted insist booked splashed occasion crown parade ordered
        fit require sharing split requested fancied frankly clearly perhaps sadly apparently
        unfortunately alas mind pen’s page’s book’s quill’s speech’s pie’s hat’s ink’s toast’s chair’s
        demanding name add written forgot forgotten table words divided speech toast notes tablecloth
        pocket hidden put went turn turned makes made inn dawn pie demand baked celebration
        commissioned march arranged sent reserved brought asked planned morning cutting share cut spoon
        chair extra left halves victory modest tiny gold saved quietly neatly
        """.split(whereSeparator: { $0.isWhitespace }).map(String.init))

    func checked(_ raw: String, index: Int) -> String? {
        guard ideas.indices.contains(index) else { return nil }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "'", with: "’")
        guard (fact.count + 1 + text.count) <= 64, text.last == ".",
              text.dropLast().unicodeScalars.allSatisfy({
                  (65...90).contains($0.value) || (97...122).contains($0.value) || $0 == " " || $0 == "’" || $0 == ","
              }) else { return nil }
        let sentence = text.dropLast().replacingOccurrences(of: ", ", with: " ")
        guard !sentence.contains(",") else { return nil }
        let tokens = sentence.components(separatedBy: " ")
        guard (4...9).contains(tokens.count), let first = tokens.first,
              ["I", "My", "The", "I’ve", "I’ll", "I’m", "I’d"].contains(first),
              tokens.dropFirst().allSatisfy({ $0 == $0.lowercased() }) else { return nil }
        let words = tokens.map { $0.lowercased() }
        let object = ideas[index].object
        guard words.allSatisfy(Self.vocabulary.contains),
              words.contains(object) || words.contains(object + "’s"),
              !zip(words, words.dropFirst()).contains(where: { $0 == $1 }) else { return nil }
        // A crown alone loses the joke about having to share it. Likewise,
        // the paper Rook folds up has to be his victory speech.
        if self == .level, ["chair", "crown"].contains(object),
           !words.contains("one") && !words.contains("single") { return nil }
        if self == .ahead, ["napkin", "boat", "hat"].contains(object),
           !words.contains("speech") && !words.contains("notes") { return nil }
        if self == .level, object == "spoon",
           !words.contains("another") && !words.contains("extra") && !words.contains("spare") { return nil }
        if self == .record, object == "book", !words.contains("bigger") { return nil }
        return fact + " " + text
    }

    func draft(index: Int) async -> String? {
        #if canImport(FoundationModels)
        guard #available(iOS 26, macOS 26, *), !Task.isCancelled, ideas.indices.contains(index),
              case .available = SystemLanguageModel.default.availability else { return nil }
        let session = LanguageModelSession(model: .default, instructions: """
            Write dialogue for a dry British comedy set in a village inn.
            Rewrite a line in the speaker’s own voice. Keep the joke and the same object.
            Return just one sentence of 4–8 words, starting with I, My or The. No quotes or questions.
            Example: I had a medal made -> I may have ordered myself a medal.
            Example: My hat is too small -> My head has rather outgrown my hat.
            """)
        do {
            let result = try await session.respond(to: """
                Rewrite: \(ideas[index].line)
                Keep the exact word \(ideas[index].object). Use plain everyday words.
                """, options: GenerationOptions(samplingMode: .random(top: 24), temperature: 0.85, maximumResponseTokens: 32))
            return result.content
        } catch { return nil }
        #else
        return nil
        #endif
    }
}
