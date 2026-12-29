import Foundation
import IronroadCore
import Observation

/// The player's Whetstones at work and what they have paid, as the server last
/// said, and the using of a new one. Nothing shows while the server has none
/// to offer or is too old to know of them.
@MainActor @Observable
final class WhetstoneBook {
    typealias Fetch = @Sendable (URL, String) async throws -> WhetstonesPayload
    typealias Send = @Sendable (URL, _ readKey: String, _ writeKey: String, WhetstoneUseRequest) async throws -> WhetstoneUseResponse

    enum Answer: Equatable {
        case used(String), refused(String)
    }

    private var stored: (scope: String, payload: WhetstonesPayload)?
    private(set) var isSending = false
    @ObservationIgnored private let settings: ConnectionSettings
    @ObservationIgnored private let fetch: Fetch
    @ObservationIgnored private let send: Send
    /// Sent and not answered, so trying that skill again repeats the same request. Memory is enough:
    /// if it landed, the server refuses a second stone on the skill anyway.
    @ObservationIgnored private var unanswered: [String: WhetstoneUseRequest] = [:]
    @ObservationIgnored private var reading = 0

    init(settings: ConnectionSettings, fetch: Fetch? = nil, send: Send? = nil) {
        self.settings = settings
        self.fetch = fetch ?? { url, key in try await SkillsAPIClient(baseURL: url, readKey: key).whetstones() }
        self.send = send ?? { url, readKey, writeKey, request in
            try await SkillsAPIClient(baseURL: url, readKey: readKey, appWriteKey: writeKey).useWhetstone(request)
        }
    }

    private var scope: String { ReadRequestIdentity.current(settings).scope }
    private var payload: WhetstonesPayload? { stored?.scope == scope ? stored?.payload : nil }

    var canUse: Bool { payload?.canUse == true }
    var atWork: [WhetstoneAtWork] { payload?.atWork ?? [] }
    var payments: [WhetstonePayment] { payload?.payments ?? [] }
    func stone(on skill: Skill) -> WhetstoneAtWork? { payload?.stone(on: skill) }

    /// Keeps the last answer when this one does not come.
    func refresh() async {
        guard let read = settings.configuration else { return }
        reading &+= 1
        let (turn, asked) = (reading, scope)
        guard let payload = try? await fetch(read.url, read.key), turn == reading, asked == scope else { return }
        stored = (asked, payload)
        // A stone seen at work has answered for the request that was lost. Kept, that request would be
        // repeated for the next stone on this skill, and the server would only repeat its first answer.
        for stone in payload.atWork { unanswered[Self.key(asked, stone.skill)] = nil }
    }

    private static func key(_ scope: String, _ skill: Skill) -> String { "\(scope):\(skill.rawValue)" }

    /// Nil when one is being used already, or the account changed before the answer came.
    func use(on skill: Skill) async -> Answer? {
        guard !isSending else { return nil }
        guard let read = settings.configuration, let write = settings.writeConfiguration, write.url == read.url else {
            return .refused(WhetstonePresentation.writeKey)
        }
        isSending = true
        defer { isSending = false }
        let asked = scope
        let key = Self.key(asked, skill)
        let request = unanswered[key] ?? WhetstoneUseRequest(
            requestID: Whetstone.requestIDPrefix + UUID().uuidString.lowercased(), skill: skill)
        unanswered[key] = request
        let answer: Answer
        do {
            let reply = try await send(read.url, read.key, write.key, request)
            unanswered[key] = nil
            answer = .used(Whetstone.usedMessage(on: skill, charge: reply.stone.charge))
        } catch let refusal as ItemMixRefusal {
            unanswered[key] = nil
            answer = .refused(refusal.message)
        } catch SkillsAPIError.unauthorised {
            answer = .refused(WhetstonePresentation.writeKey)
        } catch {
            answer = .refused(WhetstonePresentation.unconfirmed)
        }
        await refresh()
        return asked == scope ? answer : nil
    }
}
