import Foundation
import Hummingbird
import IronroadCore
import Logging

/// The skill ledger and the Bag must show the same bonuses. Only the shop's
/// open flag is needed here, never the ability to make a trade.
struct BagPresentation: Sendable {
    let xpStore: any SkillXPStore
    let outfits: OutfitLadder?
    let shopIsOpen: @Sendable () -> Bool

    // Atrophy cannot lock a player out of earned gear (EP13). Combat
    // damage still uses the current level.
    func wearLevels(for user: UserID) async throws -> [Skill: Int] {
        let totals = try await xpStore.totals(for: user)
        return Dictionary(uniqueKeysWithValues: totals.map { ($0.skill, $0.peakLevel) })
    }

    // Tell the app what the server pays for the gear the player wears.
    func withWornBoost(_ bag: BagPayload, for user: UserID) async throws -> BagPayload {
        let bag = bag.withShopOpen(shopIsOpen())
        guard let outfits else { return bag }
        let worn = bag.wornBySlot, levels = try await wearLevels(for: user)
        return bag.withLiftingXPMultiplier(outfits.wornPieces(
            worn, levelsBySkill: levels, smithGear: bag.gear?.smithPiece(worn[.body])).liftingXPMultiplier)
            .withSkillGear(ScoringVersion.withOutfits.skillGear?.boosts(worn: worn, levelsBySkill: levels))
    }

    func withPieceBoost(_ find: EquipmentDiscoveryPayload) -> EquipmentDiscoveryPayload {
        find.withLiftingXPMultiplier(outfits?.multiplier(for: find.item.id))
    }
}

/// Inventory requests are registered on the same player gateway as Train.
/// The two callbacks keep the road and fight rules in one place.
struct BagRoutes: Sendable {
    let bag: (any BagStore)?
    let mixing: (any ItemMixStore)?
    let drinking: (any ItemDrinkStore)?
    let equipmentDiscoveries: (any EquipmentDiscoveryStore)?
    let lamps: (any LampStore)?
    let whetstones: (any WhetstoneStore)?
    let presentation: BagPresentation
    let loseFightLeftOpen: @Sendable (UserID) async throws -> Void
    let openNextRegion: @Sendable (UserID) async -> Void
    let now: @Sendable () -> Date
    let logger: Logger

    func mount(on players: PlayerRoutes, mixingEnabled: Bool, workoutItemIDs: Set<ItemID>) {
        let canMix = mixingEnabled && mixing != nil
            && ItemRecipeBook.builtIn.available(workoutItemIDs: workoutItemIDs)
        mountRecipes(on: players, canMix: canMix)
        mountItems(on: players, canMix: canMix)
        mountDiscoveries(on: players)
        mountPile(on: players)
        mountLamps(on: players)
        mountWhetstones(on: players)
    }

    private func bagReply(_ payload: BagPayload, canMix: Bool, for user: UserID) async throws -> BagPayload {
        try await presentation.withWornBoost(payload.withMixingAvailable(canMix), for: user)
    }

    private func bagUnavailable() -> Response {
        apiError(.serviceUnavailable, code: "service_unavailable",
            message: "The bag is temporarily unavailable.")
    }

    private func mountRecipes(on players: PlayerRoutes, canMix: Bool) {
        players.post("/bag/mix", .appWrite, refusal: .saying("Item write access is required.")) { request, _, caller -> Response in
            guard canMix, let mixing else {
                return apiError(.serviceUnavailable, code: "mixing_unavailable", message: "Mixing is not available yet.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let action = try decodeExactJSON(ItemMixRequest.self, from: data,
                    keys: ["requestID", "firstItemID", "secondItemID"])
                guard UUID(uuidString: action.requestID) != nil,
                    [action.firstItemID, action.secondItemID].allSatisfy({ !$0.rawValue.isEmpty && $0.rawValue.utf8.count <= 128 }) else {
                    return apiError(.badRequest, code: "invalid_request", message: "The mixing request is invalid.")
                }
                switch try await mixing.mix(action, at: now(), for: caller.user) {
                case .mixed(let reply):
                    let updated = try await bagReply(reply.bag, canMix: canMix, for: caller.user)
                    return try apiJSONResponse(.ok, ItemMixResponse(bag: updated,
                        recipeID: reply.recipeID, output: reply.output, message: reply.message, duplicate: reply.duplicate))
                case .insufficientIngredients:
                    return apiError(.conflict, code: "missing_ingredients", message: "You no longer have enough of those ingredients.")
                case .requestConflict:
                    return apiError(.conflict, code: "mix_request_conflict", message: "This mixing request has already been used.")
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The request exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request", message: "The request does not match the mixing contract.")
            } catch {
                logger.error("Could not mix bag items", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }

        players.post("/bag/drink", .appWrite, watch: .ordinary,
                     refusal: .saying("Item write access is required.")) { request, _, caller -> Response in
            guard canMix, let drinking else {
                return apiError(.serviceUnavailable, code: "drinking_unavailable", message: "Drinking is not available yet.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let action = try decodeExactJSON(ItemDrinkRequest.self, from: data, keys: ["requestID", "itemID"])
                guard UUID(uuidString: action.requestID) != nil,
                    !action.itemID.rawValue.isEmpty, action.itemID.rawValue.utf8.count <= 128 else {
                    return apiError(.badRequest, code: "invalid_request", message: "The drinking request is invalid.")
                }
                switch try await drinking.drink(action, at: now(), for: caller.user) {
                case .drunk(let reply):
                    let updated = try await bagReply(reply.bag, canMix: canMix, for: caller.user)
                    return try apiJSONResponse(.ok, ItemDrinkResponse(bag: updated,
                        itemID: reply.itemID, message: reply.message, duplicate: reply.duplicate))
                case .noEffect:
                    return apiError(.badRequest, code: "drink_has_no_effect",
                        message: "Drinking that does nothing, so it stays in your bag.")
                case .alreadyWaiting(let waiting):
                    return apiError(.conflict, code: "boost_already_waiting", message: ItemDrinking.alreadyWaitingMessage(for: waiting))
                case .notHeld:
                    return apiError(.conflict, code: "drink_not_held", message: "Your bag does not hold that drink.")
                case .requestConflict:
                    return apiError(.conflict, code: "drink_request_conflict", message: "This drinking request has already been used.")
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The request exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request", message: "The request does not match the drinking contract.")
            } catch {
                logger.error("Could not drink a bag item", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }
    }

    private func mountItems(on players: PlayerRoutes, canMix: Bool) {
        players.get("/bag", .read) { _, _, caller -> Response in
            guard let bag else { return bagUnavailable() }
            do {
                try await loseFightLeftOpen(caller.user)
                let payload = try await bag.bag(for: caller.user)
                return try apiJSONResponse(.ok, try await bagReply(payload, canMix: canMix, for: caller.user))
            } catch {
                logger.error("Could not read the bag", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }

        players.put("/bag/worn/:slot", .appWrite, watch: .ordinary) { request, context, caller -> Response in
            guard let bag else { return bagUnavailable() }
            guard let slot = context.parameters.get("slot").flatMap(WornSlot.init(rawValue:)) else {
                return apiError(.notFound, code: "slot_not_found", message: "No such slot.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let update = try decodeExactJSON(WornSlotUpdateRequest.self, from: data, keys: ["itemID"])
                let user = caller.user
                let levelsBySkill = try await presentation.wearLevels(for: user)
                switch try await bag.wear(
                    itemID: update.itemID.map { ItemID(rawValue: $0) }, slot: slot,
                    levelsBySkill: levelsBySkill, at: now(), for: user
                ) {
                case .updated(let payload):
                    return try apiJSONResponse(.ok, try await bagReply(payload, canMix: canMix, for: user))
                case .unknownItem:
                    return apiError(.notFound, code: "item_not_found", message: "No such item.")
                case .notOwned:
                    return apiError(.conflict, code: "item_not_owned", message: "That item is not in your inventory.")
                case .wrongSlot:
                    return apiError(.badRequest, code: "wrong_slot", message: "That item does not fit this slot.")
                case .requirementNotMet(let requirement):
                    return apiError(.conflict, code: "requirement_not_met",
                        message: requirement.refusal)
                case .broken:
                    return itemBroken()
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the bag contract.")
            } catch {
                logger.error("Could not update the worn slot", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }

        // Pays Kinetics to make a worn piece whole again (`GearWear`). The
        // answer is the bag, whose piece reads 100 and is still off. A Watch key
        // spends no Kinetics.
        players.post("/bag/repairs", .appWrite) { request, _, caller -> Response in
            guard let bag else { return bagUnavailable() }
            do {
                let data = try await collectAppMutationBody(request)
                let repair = try decodeExactJSON(GearRepairRequest.self, from: data, keys: ["transactionID", "itemID", "thousandths"])
                guard repair.transactionID.range(of: GearRepairRequest.transactionIDPattern, options: .regularExpression) != nil else {
                    return apiError(.badRequest, code: "invalid_request",
                        message: "transactionID must be a lowercase UUID prefixed with 'repair-'.", reason: "transactionID")
                }
                try await loseFightLeftOpen(caller.user)
                switch try await bag.repair(repair, at: now(), for: caller.user) {
                case .repaired(let payload):
                    return try apiJSONResponse(.ok, try await bagReply(payload, canMix: canMix, for: caller.user))
                case .refused(let refusal):
                    return apiError(.conflict, code: refusal.rawValue, message: GearWearCopy.refusal(refusal))
                case .conflict:
                    return apiError(.conflict, code: "gear_repair_conflict",
                        message: "This transaction id already paid for a different repair.")
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The request body exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request", message: "The request does not match the repair contract.")
            } catch {
                logger.error("Could not repair a piece of gear", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }
    }

    private func mountDiscoveries(on players: PlayerRoutes) {
        // Saved equipment finds: reads cannot roll or grant anything. Actions
        // take the app-write key, or a Watch's own.
        players.get("/equipment-discoveries", .read, refusal: .saying("Read access is required.")) { request, _, caller -> Response in
            guard let equipmentDiscoveries else { return bagUnavailable() }
            let rawLimit = request.uri.queryParameters["limit"] ?? "50"
            let rawUnseen = request.uri.queryParameters["unseen"] ?? "false"
            let workoutID = request.uri.queryParameters["workoutID"].map(String.init)
            guard let limit = Int(rawLimit), (1...100).contains(limit),
                  ["true", "false"].contains(rawUnseen),
                  workoutID.map({ !$0.isEmpty && $0.utf8.count <= 256 }) ?? true else {
                return apiError(.badRequest, code: "invalid_request", message: "The find query is invalid.")
            }
            do {
                let page = try await equipmentDiscoveries.list(
                    workoutID: workoutID, unseenOnly: rawUnseen == "true", limit: limit,
                    for: caller.user)
                return try apiJSONResponse(.ok, EquipmentDiscoveryPage(items: page.items.map(presentation.withPieceBoost)))
            } catch {
                logger.error("Could not read equipment finds", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }
        players.get("/equipment-discoveries/:id", .read, refusal: .saying("Read access is required.")) { _, context, caller -> Response in
            guard let equipmentDiscoveries else { return bagUnavailable() }
            guard let id = context.parameters.get("id"), WorkoutOutcomeIdentifiers.isValidEventID(id) else {
                return apiError(.badRequest, code: "invalid_request", message: "The find identifier is invalid.")
            }
            do {
                guard let find = try await equipmentDiscoveries.discovery(id: id, for: caller.user) else {
                    return apiError(.notFound, code: "find_not_found", message: "This find is unavailable.")
                }
                return try apiJSONResponse(.ok, presentation.withPieceBoost(find))
            } catch {
                logger.error("Could not read equipment find", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }
        players.post("/equipment-discoveries/:id/action", .appWrite, watch: .ordinary,
                     refusal: .saying("Item write access is required.")) { request, context, caller -> Response in
            guard let equipmentDiscoveries else { return bagUnavailable() }
            guard let id = context.parameters.get("id"), WorkoutOutcomeIdentifiers.isValidEventID(id) else {
                return apiError(.badRequest, code: "invalid_request", message: "The find identifier is invalid.")
            }
            do {
                let data = try await collectAppMutationBody(request)
                let action = try decodeExactJSON(EquipmentDiscoveryActionRequest.self, from: data,
                    keys: ["operationID", "choice", "expectedSlotItemID", "expectedEquipmentStateToken"])
                guard UUID(uuidString: action.operationID) != nil,
                      !action.expectedEquipmentStateToken.isEmpty,
                      action.expectedEquipmentStateToken.utf8.count <= 4096 else {
                    return apiError(.badRequest, code: "invalid_request", message: "The action identifier is invalid.")
                }
                let user = caller.user
                let levelsBySkill = try await presentation.wearLevels(for: user)
                switch try await equipmentDiscoveries.act(id: id, request: action,
                    levelsBySkill: levelsBySkill, at: now(), for: user) {
                case .applied(let find): return try apiJSONResponse(.ok, presentation.withPieceBoost(find))
                case .notFound: return apiError(.notFound, code: "find_not_found", message: "This find is unavailable.")
                case .notOwned: return apiError(.conflict, code: "item_not_owned", message: "This item is no longer in your inventory.")
                case .requirementNotMet(let requirement):
                    return apiError(.conflict, code: "requirement_not_met", message: requirement.refusal)
                case .broken: return itemBroken()
                case .staleSlot:
                    return apiError(.conflict, code: "stale_slot", message: "Your equipment changed. Refresh before equipping this item.")
                case .operationConflict:
                    return apiError(.conflict, code: "operation_conflict", message: "This action identifier has already been used.")
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large", message: "The request exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request", message: "The request does not match the find contract.")
            } catch {
                logger.error("Could not act on equipment find", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }
    }

    private func mountPile(on players: PlayerRoutes) {
        players.get("/pile", .read) { _, _, caller -> Response in
            guard let bag else { return bagUnavailable() }
            do {
                try await loseFightLeftOpen(caller.user)
                await openNextRegion(caller.user)
                return try apiJSONResponse(.ok, try await bag.pile(at: now(), for: caller.user))
            } catch {
                logger.error("Could not read the pile", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }

        players.post("/pile/recover", .appWrite) { _, _, caller -> Response in
            guard let bag else { return bagUnavailable() }
            do {
                try await loseFightLeftOpen(caller.user)
                await openNextRegion(caller.user)
                return try apiJSONResponse(.ok, try await bag.recoverPile(at: now(), for: caller.user))
            } catch {
                logger.error("Could not recover the pile", metadata: ["error": .string(String(describing: error))])
                return bagUnavailable()
            }
        }
    }

    private func mountLamps(on players: PlayerRoutes) {
        @Sendable func lampsUnavailable() -> Response {
            apiError(.serviceUnavailable, code: "service_unavailable",
                message: "Lamps are temporarily unavailable.")
        }

        // Rubbing lamps (`it-lamps`). The shop's idempotency contract: the
        // same `requestID` and body replays `200` with `duplicate: true`; the
        // same id under a different body is `409 lamp_request_conflict`.
        players.post("/bag/lamps/spend", .appWrite, watch: .ordinary) { request, _, caller -> Response in
            guard let lamps else { return lampsUnavailable() }
            do {
                let data = try await collectAppMutationBody(request)
                let spend = try decodeExactJSON(
                    LampSpendRequest.self, from: data, keys: ["requestID", "itemID", "skill", "quantity"]
                )
                guard LampSpendConstants.isValidRequestID(spend.requestID) else {
                    return apiError(.badRequest, code: "lamp_request_invalid",
                        message: "requestID must be a lowercase UUID prefixed with 'lamp-'.", reason: "requestID")
                }
                switch try await lamps.spend(spend, at: now(), for: caller.user) {
                case .recorded(let response), .duplicate(let response):
                    return try apiJSONResponse(.ok, response)
                case .conflict:
                    return apiError(.conflict, code: "lamp_request_conflict",
                        message: "This request id was already recorded with a different body.")
                case .refused(.notALamp):
                    return apiError(.badRequest, code: "not_a_lamp", message: "That item is not a lamp.")
                case .refused(.invalidQuantity):
                    return apiError(.badRequest, code: "lamp_request_invalid",
                        message: "quantity must be between 1 and \(LampSpendConstants.maximumQuantity).",
                        reason: "quantity")
                case .refused(.insufficientHeld):
                    return apiError(.conflict, code: "lamps_not_held",
                        message: "The bag does not hold that many of this lamp.")
                case .refused(.skillAtMaximumLevel):
                    return apiError(.conflict, code: "skill_at_maximum_level",
                        message: "A lamp would land on a skill already at level 99, so none was rubbed.")
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "lamp_request_invalid",
                    message: "The request does not match the lamp contract.")
            } catch {
                logger.error("Could not rub lamps", metadata: ["error": .string(String(describing: error))])
                return lampsUnavailable()
            }
        }
    }

    private func mountWhetstones(on players: PlayerRoutes) {
        @Sendable func whetstonesUnavailable() -> Response {
            apiError(.serviceUnavailable, code: "service_unavailable",
                message: "Whetstones are temporarily unavailable.")
        }

        players.get("/bag/whetstones", .read) { _, _, caller -> Response in
            guard let whetstones else { return whetstonesUnavailable() }
            do {
                return try apiJSONResponse(.ok, try await whetstones.whetstones(for: caller.user))
            } catch {
                logger.error("Could not read the Whetstones", metadata: ["error": .string(String(describing: error))])
                return whetstonesUnavailable()
            }
        }

        // Using a Whetstone (`it-charged-items`), under the lamps' idempotency
        // contract: the same `requestID` and body answers `200` again with
        // `duplicate: true`, and the same id under another body is refused.
        players.post("/bag/whetstones/use", .appWrite) { request, _, caller -> Response in
            guard let whetstones else { return whetstonesUnavailable() }
            do {
                let data = try await collectAppMutationBody(request)
                let use = try decodeExactJSON(WhetstoneUseRequest.self, from: data, keys: ["requestID", "skill"])
                guard Whetstone.isValidRequestID(use.requestID) else {
                    return apiError(.badRequest, code: "whetstone_request_invalid",
                        message: "requestID must be a lowercase UUID prefixed with 'whetstone-'.", reason: "requestID")
                }
                switch try await whetstones.use(use, at: now(), for: caller.user) {
                case .used(let response):
                    return try apiJSONResponse(.ok, response)
                case .conflict:
                    return apiError(.conflict, code: "whetstone_request_conflict",
                        message: "This request id was already recorded with a different body.")
                case .refused(.switchedOff):
                    return apiError(.serviceUnavailable, code: "whetstones_unavailable",
                        message: "Whetstones cannot be used yet.")
                case .refused(.notHeld):
                    return apiError(.conflict, code: "whetstone_not_held", message: "Your bag does not hold a Whetstone.")
                case .refused(.alreadyAtWork):
                    return apiError(.conflict, code: "whetstone_already_at_work",
                        message: Whetstone.alreadyAtWorkMessage(on: use.skill))
                case .refused(.skillAtMaximumLevel):
                    return apiError(.conflict, code: "skill_at_maximum_level",
                        message: Whetstone.skillAtMaximumLevelMessage(on: use.skill))
                }
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds 8 KiB.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "whetstone_request_invalid",
                    message: "The request does not match the Whetstone contract.")
            } catch {
                logger.error("Could not use a Whetstone", metadata: ["error": .string(String(describing: error))])
                return whetstonesUnavailable()
            }
        }
    }
}
