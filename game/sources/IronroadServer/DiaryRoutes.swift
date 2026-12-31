import Foundation
import Hummingbird
import IronroadCore
import Logging

/// Outings may be replayed from a Watch. Acknowledgements and claims use
/// ordinary Watch writes. A Watch cannot strike or restore a task.
struct DiaryRoutes: Sendable {
    let diaries: (any DiaryStore)?

    func mount(
        on players: PlayerRoutes, train: TrainService?,
        now: @escaping @Sendable () -> Date, logger: Logger
    ) {
        @Sendable func diaryFailure(_ error: Error) -> Response {
            switch error as? DiaryStoreError {
            case .unavailable:
                return apiError(.serviceUnavailable, code: "diaries_unavailable",
                    message: "The diaries are not switched on for this server.")
            case .notFound:
                return apiError(.notFound, code: "diary_not_found", message: "That diary or tier does not exist.")
            case .invalid(let reason):
                return apiError(.badRequest, code: "diary_outing_invalid",
                    message: "The request does not match the diary contract.", reason: reason)
            case .tierIncomplete:
                return apiError(.conflict, code: "diary_tier_incomplete",
                    message: "Every task in the tier must be complete before its reward is claimed.")
            case .taskNotDone:
                return apiError(.conflict, code: "diary_task_not_done", message: "That task is not currently done.")
            case .taskNotStruck:
                return apiError(.conflict, code: "diary_task_not_struck", message: "That task has no strike on record.")
            case nil:
                logger.error("Diary request failed", metadata: ["error": .string(String(describing: error))])
                return apiError(.serviceUnavailable, code: "service_unavailable",
                    message: "The diaries are temporarily unavailable.")
            }
        }

        // Strike and restore share every failure `diaryFailure` handles
        // except `.notFound`, which names a task here, not a diary or tier.
        @Sendable func diaryTaskFailure(_ error: Error) -> Response {
            if case .notFound = error as? DiaryStoreError {
                return apiError(.notFound, code: "diary_task_not_found", message: "That task does not exist.")
            }
            return diaryFailure(error)
        }

        // `GET /diaries`: read scope only, as `/events` is.
        players.get("/diaries", .read) { _, _, caller -> Response in
            guard let diaries else { return diaryFailure(DiaryStoreError.unavailable) }
            do {
                let book = try await diaries.diaries(at: now(), for: caller.user)
                let asks = train?.wantsOlderOutings(of: caller.user) ?? false
                return try apiJSONResponse(.ok, asks ? book.wantingOlderOutings() : book)
            } catch { return diaryFailure(error) }
        }

        // The duplicate-key scan is off for this body (the outings repeat
        // keys by design, as a fight's play list does). Each outing's exact key set is then checked by hand with
        // `JSONSerialization`. Not detected: a key repeated inside one
        // outing object, or a repeated top-level `outings` key — the same
        // fight choice-list precedent leaves those alone, since only the
        // player's own iPhone or Watch, with a key that may write, can send one.
        players.post("/diaries/outings", .appWrite, watch: .replay) { request, _, caller -> Response in
            guard let diaries else { return diaryFailure(DiaryStoreError.unavailable) }
            do {
                let data = try await collectAppMutationBody(request, limit: WebhookRouter.maximumDiaryOutingsBodyBytes)
                let submission = try decodeExactJSON(
                    DiaryOutingSubmission.self, from: data, keys: ["outings"], repeatedKeys: .allowed
                )
                guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let outings = object["outings"] as? [[String: Any]] else {
                    throw StrictJSONError.invalid
                }
                let requiredOutingKeys: Set<String> = ["id", "kind", "startedAt", "endedAt", "durationSeconds"]
                let optionalOutingKeys: Set<String> = ["distanceMetres", "ascentMetres"]
                for outing in outings {
                    let keys = Set(outing.keys)
                    guard requiredOutingKeys.isSubset(of: keys),
                          keys.subtracting(requiredOutingKeys).isSubset(of: optionalOutingKeys) else {
                        throw StrictJSONError.invalid
                    }
                }
                let user = caller.user
                let receivedAt = now()
                if caller.isWatch, let reason = WatchBounds.refusal(of: submission, at: receivedAt) {
                    throw DiaryStoreError.invalid(reason)
                }
                return try apiJSONResponse(.ok, try await diaries.recordOutings(submission, at: receivedAt, for: user))
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds \(WebhookRouter.maximumDiaryOutingsBodyBytes) bytes.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the diary outing contract.")
            } catch { return diaryFailure(error) }
        }

        players.post("/diaries/seen", .appWrite, watch: .ordinary) { request, _, caller -> Response in
            guard let diaries else { return diaryFailure(DiaryStoreError.unavailable) }
            do {
                let data = try await collectAppMutationBody(request, limit: WebhookRouter.maximumDiarySeenBodyBytes)
                let acknowledgement = try decodeExactJSON(DiaryAcknowledgement.self, from: data, keys: ["taskIDs"])
                let user = caller.user
                return try apiJSONResponse(.ok, try await diaries.acknowledge(acknowledgement, at: now(), for: user))
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds \(WebhookRouter.maximumDiarySeenBodyBytes) bytes.")
            } catch is DecodingError, StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The request does not match the diary contract.")
            } catch { return diaryFailure(error) }
        }

        players.post("/diaries/:diary/:tier/claim", .appWrite, watch: .ordinary) { request, context, caller -> Response in
            guard let diaries else { return diaryFailure(DiaryStoreError.unavailable) }
            guard let diary = context.parameters.get("diary").flatMap(DiaryID.init(rawValue:)),
                  let tier = context.parameters.get("tier").flatMap(DiaryTier.init(rawValue:)) else {
                return diaryFailure(DiaryStoreError.notFound)
            }
            do {
                let data = try await collectAppMutationBody(request, limit: WebhookRouter.maximumDiaryClaimBodyBytes)
                // No wire type: the route accepts nothing to decode, only
                // the two shapes an empty-bodied claim can arrive in.
                guard data.isEmpty || data == Data("{}".utf8) else { throw StrictJSONError.invalid }
                let user = caller.user
                return try apiJSONResponse(.ok, try await diaries.claimReward(
                    diary: diary, tier: tier, at: now(), for: user))
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds \(WebhookRouter.maximumDiaryClaimBodyBytes) bytes.")
            } catch StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The claim body must be empty or {}.")
            } catch { return diaryFailure(error) }
        }

        players.post("/diaries/tasks/:taskID/strike", .appWrite) { request, context, caller -> Response in
            guard let diaries else { return diaryFailure(DiaryStoreError.unavailable) }
            guard let taskID = context.parameters.get("taskID") else {
                return diaryTaskFailure(DiaryStoreError.notFound)
            }
            do {
                let data = try await collectAppMutationBody(request, limit: WebhookRouter.maximumDiaryTaskActionBodyBytes)
                // Same empty-bodied shape as claim: nothing to decode.
                guard data.isEmpty || data == Data("{}".utf8) else { throw StrictJSONError.invalid }
                let user = caller.user
                return try apiJSONResponse(.ok, try await diaries.strike(taskID: taskID, at: now(), for: user))
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds \(WebhookRouter.maximumDiaryTaskActionBodyBytes) bytes.")
            } catch StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The strike body must be empty or {}.")
            } catch { return diaryTaskFailure(error) }
        }

        players.post("/diaries/tasks/:taskID/restore", .appWrite) { request, context, caller -> Response in
            guard let diaries else { return diaryFailure(DiaryStoreError.unavailable) }
            guard let taskID = context.parameters.get("taskID") else {
                return diaryTaskFailure(DiaryStoreError.notFound)
            }
            do {
                let data = try await collectAppMutationBody(request, limit: WebhookRouter.maximumDiaryTaskActionBodyBytes)
                guard data.isEmpty || data == Data("{}".utf8) else { throw StrictJSONError.invalid }
                let user = caller.user
                return try apiJSONResponse(.ok, try await diaries.restore(taskID: taskID, at: now(), for: user))
            } catch StrictJSONError.tooLarge {
                return apiError(.contentTooLarge, code: "payload_too_large",
                    message: "The request body exceeds \(WebhookRouter.maximumDiaryTaskActionBodyBytes) bytes.")
            } catch StrictJSONError.invalid {
                return apiError(.badRequest, code: "invalid_request",
                    message: "The restore body must be empty or {}.")
            } catch { return diaryTaskFailure(error) }
        }
    }
}
