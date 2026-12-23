import Foundation
import Testing
@testable import IronroadCore

/// How the bag says a boost is waiting and the Log says one was used, and that
/// neither disturbs an app or a server that knows nothing about them.
@Suite("Drinks in the bag and the Log")
struct DrinkPayloadTests {
    private let stacks = [ItemStack(itemID: "whey_shake", quantity: 1)]
    private let worn = [WornItemPayload(slot: "feet", itemID: "wayfarer_boots")]
    private let used = [WorkoutDrinkPayload(itemID: "creatine_shake", multiplier: 1.1)]
    private let end = Date(timeIntervalSinceReferenceDate: 0)

    private var waiting: BagPayload {
        BagPayload(stacks: stacks, worn: worn, coins: 0, waitingDrinks: ["creatine_shake"])
    }

    private func summary(drinks: [WorkoutDrinkPayload]? = nil) -> WorkoutSummaryPayload {
        WorkoutSummaryPayload(id: "w", title: "Monday", startedAt: nil, endedAt: end, exerciseCount: 1,
                              attributions: [.init(skill: .chest, xp: 110)], detailsAvailable: true, drinks: drinks)
    }

    private func detail(drinks: [WorkoutDrinkPayload]? = nil) -> WorkoutDetailPayload {
        WorkoutDetailPayload(id: "w", title: "Monday", startedAt: nil, endedAt: end, attributions: [.init(skill: .chest, xp: 110)],
                             exercises: [], detailsAvailable: true, detailMessage: nil, drinks: drinks)
    }

    private func bytes(_ bag: BagPayload) throws -> String { String(decoding: try APIJSONCoding.encode(bag), as: UTF8.self) }

    /// `/workouts` answers with the plain encoder, whose key order is not fixed.
    private func bytes(_ workout: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try encoder.encode(workout), as: UTF8.self)
    }

    @Test("The bag names a waiting drink only while mixing is on; switched off, or with nothing waiting, not one byte changes")
    func bagBytes() throws {
        let rest = #""stacks":[{"itemID":"whey_shake","quantity":1}]"#, kit = #""worn":[{"itemID":"wayfarer_boots","slot":"feet"}]}"#
        let off = #"{"coins":0,"# + rest + "," + kit
        #expect(try bytes(BagPayload(stacks: stacks, worn: worn, coins: 0)) == off)
        #expect(try bytes(waiting) == off)
        #expect(try bytes(waiting.withMixingAvailable(false)) == off)
        #expect(try bytes(BagPayload(stacks: stacks, worn: worn, coins: 0, mixingAvailable: true))
            == #"{"coins":0,"mixingAvailable":true,"# + rest + "," + kit)
        #expect(try bytes(waiting.withMixingAvailable(true))
            == #"{"coins":0,"mixingAvailable":true,"# + rest + #","waitingDrinks":["creatine_shake"],"# + kit)
    }

    @Test("The phone reads back what waits, and an older server's bag as nothing waiting")
    func bagRoundTrip() throws {
        let sent = waiting.withMixingAvailable(true)
        #expect(sent.waitingDrinks == ["creatine_shake"])
        #expect(try APIJSONCoding.decode(BagPayload.self, from: APIJSONCoding.encode(sent)) == sent)
        #expect(try APIJSONCoding.decode(BagPayload.self, from: Data(#"{"stacks":[],"worn":[],"coins":0,"mixingAvailable":true}"#.utf8))
            == BagPayload(stacks: [], worn: [], coins: 0, mixingAvailable: true))
    }

    @Test("A Log row and page name the drink a workout used, and one that used none keeps its exact bytes")
    func workoutBytes() throws {
        let xp = #"{"attributions":[{"displayName":"Chest","skill":"chest","xp":110}],"detailsAvailable":true,"#
        let line = #""drinks":[{"itemID":"creatine_shake","multiplier":1.1}],"#
        let row = #""endedAt":0,"exerciseCount":1,"id":"w","title":"Monday","totalXP":110}"#
        let page = #""endedAt":0,"exercises":[],"id":"w","title":"Monday","totalXP":110}"#
        #expect(try bytes(summary()) == xp + row)
        #expect(try bytes(summary(drinks: used)) == xp + line + row)
        #expect(try bytes(detail()) == xp + page)
        #expect(try bytes(detail(drinks: used)) == xp + line + page)
        #expect(try JSONDecoder().decode(WorkoutSummaryPayload.self, from: Data(bytes(summary(drinks: used)).utf8)) == summary(drinks: used))
        #expect(try JSONDecoder().decode(WorkoutSummaryPayload.self, from: Data(bytes(summary()).utf8)).drinks == nil)
        #expect(try JSONDecoder().decode(WorkoutDetailPayload.self, from: Data(bytes(detail(drinks: used)).utf8)) == detail(drinks: used))
    }

    // MARK: - The app players already have

    @Test("The installed app reads a bag with a boost waiting, and a mix's answer that carries one, as it always has")
    func installedAppReadsTheBag() throws {
        let sent = waiting.withMixingAvailable(true)
        let bag = try APIJSONCoding.decode(Installed.Bag.self, from: APIJSONCoding.encode(sent))
        #expect(bag.stacks == stacks && bag.worn == worn && bag.coins == 0 && bag.mixingAvailable)
        let mixed = ItemMixResponse(bag: sent, recipeID: "fortify_whey", output: ItemStack(itemID: "fortified_whey_shake", quantity: 1),
                                    message: "You stir the whey into the shake.", duplicate: false)
        let reply = try APIJSONCoding.decode(Installed.MixReply.self, from: APIJSONCoding.encode(mixed))
        #expect(reply.bag.stacks == stacks && reply.bag.mixingAvailable)
        #expect(reply.recipeID == mixed.recipeID && reply.output == mixed.output && reply.message == mixed.message && !reply.duplicate)
    }

    @Test("The installed app reads a Log row and page that name a drink as it always has")
    func installedAppReadsTheLog() throws {
        let list = WorkoutListPayload(workouts: [summary(drinks: used), summary()])
        let rows = try JSONDecoder().decode(Installed.WorkoutList.self, from: JSONEncoder().encode(list)).workouts
        #expect(rows.map(\.id) == ["w", "w"] && rows.allSatisfy { $0.totalXP == 110 && $0.attributions == summary().attributions })
        #expect(rows.allSatisfy { $0.title == "Monday" && $0.endedAt == end && $0.exerciseCount == 1 && $0.detailsAvailable })
        let page = try JSONDecoder().decode(Installed.WorkoutPage.self, from: JSONEncoder().encode(detail(drinks: used)))
        #expect(page.id == "w" && page.totalXP == 110 && page.attributions == summary().attributions && page.detailsAvailable)
    }

    /// The reading types of TestFlight 3606, copied from commit 78e6ff0 before
    /// drinks existed. They stand for a build already on people's phones, so
    /// they are never brought up to date.
    private enum Installed {
        struct Bag: Decodable {
            let stacks: [ItemStack]
            let worn: [WornItemPayload]
            let coins: Int
            let mixingAvailable: Bool

            private enum CodingKeys: String, CodingKey { case stacks, worn, coins, mixingAvailable }
            init(from decoder: any Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                stacks = try c.decode([ItemStack].self, forKey: .stacks)
                worn = try c.decode([WornItemPayload].self, forKey: .worn)
                coins = try c.decode(Int.self, forKey: .coins)
                mixingAvailable = try c.decodeIfPresent(Bool.self, forKey: .mixingAvailable) ?? false
            }
        }

        struct MixReply: Decodable {
            let bag: Bag
            let recipeID: String?
            let output: ItemStack?
            let message: String
            let duplicate: Bool
        }

        struct WorkoutList: Decodable { let workouts: [WorkoutRow] }

        struct WorkoutRow: Decodable {
            private var newBest: Bool?
            let id: String
            let title: String
            let startedAt: Date?
            let endedAt: Date
            let totalXP: Double
            let exerciseCount: Int
            let attributions: [WorkoutXPAttributionPayload]
            let detailsAvailable: Bool
            let recoveryEnergyDebit: RecoveryEnergyWorkoutDebit?
            let recoveryEnergyXP: RecoveryEnergyXPOutcomePayload?
            let bonusWeekend: BonusWeekend?
            let bonusAttributions: [WorkoutXPAttributionPayload]?
            let historyAdjustments: [WorkoutHistoryAdjustmentPayload]?

            private enum CodingKeys: String, CodingKey {
                case id, title, startedAt, endedAt, totalXP, exerciseCount, attributions, detailsAvailable, recoveryEnergyDebit, recoveryEnergyXP, bonusWeekend, bonusAttributions, historyAdjustments
                case newBest = "hasNewBest"
            }
        }

        struct WorkoutPage: Decodable {
            var newBests: [WorkoutNewBestPayload]?
            let id: String
            let title: String
            let startedAt: Date?
            let endedAt: Date
            let totalXP: Double
            let attributions: [WorkoutXPAttributionPayload]
            let exercises: [WorkoutExercisePayload]
            let detailsAvailable: Bool
            let detailMessage: String?
            let recoveryEnergyDebit: RecoveryEnergyWorkoutDebit?
            let recoveryEnergyXP: RecoveryEnergyXPOutcomePayload?
            let bonusWeekend: BonusWeekend?
            let bonusAttributions: [WorkoutXPAttributionPayload]?
            let historyAdjustments: [WorkoutHistoryAdjustmentPayload]?
            let activity: ActivityReceiptPayload?
            let activities: [ActivityReceiptPayload]?
            let frozenOriginal: Bool?
            let sourceRemoved: Bool?
        }
    }
}
