import IronroadCore

/// What the player settles from this Watch: the boxes they open and the questions they answer. Each goes
/// out through `actions`, and what it changes is then read again directly (`reread`).
extension WatchWorkoutHub {
    func boxRequests(account: @escaping @MainActor () -> String) -> WatchBoxRequests {
        .init(account: account, list: { [weak self] in try await self?.drops() ?? .none },
              open: { [actions] in await actions.openBox($0) },
              reread: { [weak self] in await self?.reread([.bag, .results]) })
    }

    func questionRequests(account: @escaping @MainActor () -> String) -> WatchQuestionRequests {
        .init(account: account, answer: { [actions] in await actions.answer(recordID: $0, answer: $1) },
              reread: { [weak self] in await self?.reread([.history, .skills, .results]) })
    }

    /// A box offered in History. The list does not say which boxes are clue caskets. The result that
    /// brought one does, while the Watch still has that.
    func box(_ dropID: String) -> SealedRewardReveal {
        results.items.lazy.compactMap { SealedRewardReveal(reward: $0.workoutOutcome?.reward) }
            .first { $0.dropID == dropID } ?? SealedRewardReveal(sealed: dropID)
    }
}
