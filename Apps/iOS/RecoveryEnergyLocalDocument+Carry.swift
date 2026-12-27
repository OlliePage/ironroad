import IronroadCore
import Foundation

extension RecoveryEnergyLocalDocument {
    static let maximumPastRows = 60

    /// The anchor passive ticks count from. For a ledger that began here it is
    /// the instant it began; a carried one keeps the anchor it was given, or
    /// its ticks would fall at different times from the other device's.
    var passiveAnchor: Date { carriedStart?.passiveAnchor ?? activationAt }
    /// Whether this ledger counts real nights rather than standard ones. With
    /// sleep on and nothing in Health yet, counting neither would drain the
    /// player a night at a time.
    var measuresSleep: Bool {
        sleepRecoveryEnabled && (carriedStart?.countsMeasuredSleep ?? hasSeenRealNight
            ?? events.contains { $0.id.hasPrefix(SleepRecoveryReconciler.measuredNightIDPrefix) })
    }
    var isFollowing: Bool { carriedStart?.standing == .following }
    var mayAnswer: Bool { carriedStart.map { $0.standing == .keeping } ?? true }
    /// Nights still going on when the reading was taken began before it.
    var healthReadsFrom: Date {
        carriedStart.map { $0.asOf.addingTimeInterval(-RecoveryEnergyCarryOver.healthReadsBefore) } ?? activationAt
    }

    func replay() throws -> RecoveryEnergySnapshot {
        try RecoveryEnergyLedger.replay(events, schedule: schedule, startingBalance: carriedStart?.balance)
    }

    /// The balance shown for `instant`, or nil before this ledger's start.
    func balance(at instant: Date) throws -> Int? {
        guard instant >= activationAt else { return nil }
        return try RecoveryEnergyLedger.replay(events.filter { $0.effectiveAt <= instant },
            schedule: schedule, startingBalance: carriedStart?.balance).balance
    }

    /// Passive ticks and standard nights owed by `instant` and not yet here.
    func pendingRecovery(through instant: Date, timeZone: TimeZone) -> [RecoveryEnergyEvent] {
        schedule.passiveEvents(
            anchor: passiveAnchor,
            after: RecoveryEnergyRefreshOrchestration.passiveWatermark(events: events, activationAt: activationAt),
            through: instant
        ) + pendingAssumedNights(through: instant, timeZone: timeZone)
    }

    func creditingOwedNights(through instant: Date, timeZone: TimeZone) throws -> Self {
        var next = self
        for event in pendingAssumedNights(through: instant, timeZone: timeZone) {
            next.events = try RecoveryEnergyLedger.inserting(event, into: next.events, schedule: schedule)
        }
        return next
    }

    func pendingAssumedNights(through instant: Date, timeZone: TimeZone) -> [RecoveryEnergyEvent] {
        var zone = timeZone
        var measures = measuresSleep
        if let start = carriedStart, start.standing == .following {
            // What the other device will do, not what this one would.
            guard start.sleepSource == .assumed, let theirs = start.timeZone else { return [] }
            zone = theirs
            measures = false
        }
        var counted = Set(events.map(\.id))
        if let start = carriedStart, start.standing != .following {
            counted.formUnion(RecoveryEnergyCarryOver.nightIDs(in: start, schedule: schedule))
        }
        return schedule.assumedNightEvents(
            timeZone: zone,
            after: RecoveryEnergyRefreshOrchestration.assumedNightWatermark(
                events: events, activationAt: activationAt, standardNightsFrom: standardNightsFrom),
            through: instant, sleepRecoveryEnabled: measures, existingIDs: counted)
    }

    var measuredSleepFloor: Date? {
        let own = RecoveryEnergyRefreshOrchestration.measuredSleepFloor(events: events)
        guard let carriedStart else { return own }
        let floor = RecoveryEnergyCarryOver.measuredSleepFloor(start: carriedStart, schedule: schedule)
        return own.map { max($0, floor) } ?? floor
    }

    /// Counts a read of Health into this ledger. A carried one also remembers
    /// the sleep its start already holds, so a late copy is known for what it
    /// is, but derives nothing from it.
    func reconcilingSleep(additions: [SleepRecoverySample], deletedSampleIDs: Set<String>,
                          authoritativeFullSnapshot: Bool) -> SleepRecoveryReconciliation {
        guard let carriedStart else {
            return SleepRecoveryReconciler.reconcile(
                existingSamplesByID: sleepSamplesByID, additions: additions, deletedSampleIDs: deletedSampleIDs,
                persistedEvents: events, authoritativeFullSnapshot: authoritativeFullSnapshot,
                countsNightsEndingAfter: measuredSleepFloor)
        }
        let known = SleepRecoveryReconciler.reconcile(
            existingSamplesByID: sleepSamplesByID, additions: additions, deletedSampleIDs: deletedSampleIDs,
            authoritativeFullSnapshot: authoritativeFullSnapshot).sampleIndex
        let before = RecoveryEnergyCarryOver.samplesNotInStart(sleepSamplesByID, start: carriedStart)
        let after = RecoveryEnergyCarryOver.samplesNotInStart(known, start: carriedStart)
        let counted = SleepRecoveryReconciler.reconcile(
            existingSamplesByID: before, additions: after.values.filter { before[$0.id] != $0 },
            deletedSampleIDs: Set(before.keys).subtracting(after.keys), persistedEvents: events,
            countsNightsEndingAfter: measuredSleepFloor)
        return SleepRecoveryReconciliation(
            sampleIndex: known, nights: counted.nights,
            upsertedEvents: counted.upsertedEvents.map { $0.movedNoEarlierThan(activationAt) },
            removedEventIDs: counted.removedEventIDs)
    }

    /// Whether a morning has come that the keeper's reading was too early for.
    func followedNightIsMissing(at instant: Date, timeZone: TimeZone) -> Bool {
        guard let start = carriedStart, start.standing == .following, start.sleepSource == .measured else { return false }
        let read = start.confirmedAt.addingTimeInterval(RecoveryEnergyCarryOver.mayAlreadyHaveWoken)
        return !schedule.assumedNightEvents(timeZone: start.timeZone ?? timeZone, after: read,
                                            through: instant, sleepRecoveryEnabled: false, existingIDs: []).isEmpty
    }

    func event(for debit: RecoveryEnergyWorkoutDebitPayload) -> RecoveryEnergyEvent? {
        if let carriedStart { return RecoveryEnergyCarryOver.event(for: debit, start: carriedStart) }
        return debit.occurredAt >= activationAt ? debit.event : nil
    }

    /// Whether `reading` says anything this ledger does not already show.
    func agrees(with reading: RecoveryEnergyReadingPayload.Reading) -> Bool {
        guard let start = carriedStart, start.standing == .following,
              reading.asOf >= start.asOf,
              workoutCursor >= reading.workoutCursor,
              (costRevisionCursor ?? 0) >= (reading.costRevisionCursor ?? 0),
              start.sleepSource == reading.sleepSource,
              start.timeZoneIdentifier == reading.timeZoneIdentifier,
              abs(schedule.passiveAnchor(for: start.passiveAnchor, at: reading.asOf)
                    .timeIntervalSince(reading.passiveAnchor)) < 1
        else { return false }
        return (try? balance(sharedWith: reading)) == reading.balance
    }

    /// Everything here but the workouts the server heard of after `reading`.
    private func events(sharedWith reading: RecoveryEnergyReadingPayload.Reading) -> [RecoveryEnergyEvent] {
        guard let later = carriedStart?.workoutsSince else { return events }
        return events.filter { (later[$0.id] ?? 0) <= reading.workoutCursor }
    }

    private func balance(sharedWith reading: RecoveryEnergyReadingPayload.Reading) throws -> Int? {
        var shared = self
        shared.events = events(sharedWith: reading)
        return try shared.balance(at: reading.asOf)
    }

    /// The time up to which `reading` may contain sleep this ledger lacks. A
    /// follower counts none of its own, so a reading that still agrees with it
    /// shows that the keeper has counted none since this ledger's start.
    func sleepKnownThrough(_ reading: RecoveryEnergyReadingPayload.Reading) -> Date {
        agrees(with: reading) ? activationAt : reading.asOf
    }

    /// Notes that `reading` says what this ledger already shows.
    func confirmed(by reading: RecoveryEnergyReadingPayload.Reading) -> Self {
        var next = self
        next.carriedStart?.confirmedAt = reading.asOf
        next.carriedStart?.confirmedSnapshotID = reading.snapshotID
        next.carriedStart?.workoutsSince = (carriedStart?.workoutsSince ?? [:]).filter { $0.value > reading.workoutCursor }
        return next
    }

    /// A follower that agrees with the newest reading keeps its own facts when
    /// it takes over, so a night the keeper lacked goes in at its true time.
    /// `freshNight` is when the real night it takes over with ended.
    func claiming(_ reading: RecoveryEnergyReadingPayload.Reading, freshNight: Date?,
                  timeZone: TimeZone) -> Self {
        var next = confirmed(by: reading)
        guard let start = carriedStart else { return self }
        next.carriedStart?.standing = .claiming
        next.carriedStart?.countsMeasuredSleep = sleepRecoveryEnabled && freshNight != nil
        if let freshNight {
            // Opened just after 07:00, this device expected the keeper to count
            // a standard night. The real one is that same night.
            next.events.removeAll {
                $0.isAssumedNight && $0.effectiveAt > reading.asOf
                    && abs($0.effectiveAt.timeIntervalSince(freshNight)) <= RecoveryEnergyRefreshOrchestration.sameNightWindow
            }
        }
        next.standardNightsFrom = RecoveryEnergyCarryOver.standardNightsFrom(
            start: start, schedule: schedule, timeZone: timeZone)
        next.healthKitAnchor = nil
        next.sleepAuthoritativeReadPending = sleepRecoveryEnabled
        return next
    }

    /// This claimant as the follower it was. The nights it counted for itself
    /// go; those the keeper counts are owed again and come back.
    func followingAgain() -> Self {
        var next = self
        next.carriedStart?.standing = .following
        next.carriedStart?.countsMeasuredSleep = false
        next.events.removeAll { $0.kind == .sleep }
        next.standardNightsFrom = nil
        next.healthKitAnchor = nil
        next.sleepSamplesByID = [:]
        next.lastSleepRefreshFailed = false
        return next
    }

    /// This follower as the keeper the server says it is. `reading` is its own.
    func keeping(asOf reading: RecoveryEnergyReadingPayload.Reading?, timeZone: TimeZone) -> Self {
        var next = reading.map { claiming($0, freshNight: nil, timeZone: timeZone) } ?? self
        if let reading, reading.sleepSource == .measured {
            next.carriedStart?.countsMeasuredSleep = sleepRecoveryEnabled
            // It claimed with a real night. The standard one it has expected of
            // the other device again since is that same night.
            let known = max(carriedStart?.confirmedAt ?? activationAt,
                            reading.asOf.addingTimeInterval(-RecoveryEnergyRefreshOrchestration.sleepEvidenceMaximumAge))
            next.events.removeAll { $0.isAssumedNight && $0.effectiveAt > known && $0.effectiveAt <= reading.asOf }
        }
        next.carriedStart?.standing = .keeping
        return next
    }

    /// Starts this ledger again from `reading`. Its identity, revision count,
    /// sleep setting and rules stay; every fact before the reading is now in
    /// the reading's balance and is kept only as rows to show.
    func carriedOver(
        from reading: RecoveryEnergyReadingPayload.Reading, standing: RecoveryEnergyCarriedStart.Standing,
        holdsFreshNight: Bool, schedule: RecoveryEnergyRulesSchedule, timeZone: TimeZone
    ) throws -> Self {
        let start = RecoveryEnergyCarriedStart(reading, standing: standing,
                                               countsMeasuredSleep: sleepRecoveryEnabled && holdsFreshNight)
        var next = self
        next.schemaVersion = Self.carriedSchemaVersion
        next.carriedStart = start
        next.activationAt = start.asOf
        next.rulesSchedule = schedule
        next.workoutCursor = start.workoutCursor
        next.costRevisionCursor = start.costRevisionCursor
        next.lastPassiveIntervalIndex = nil
        next.events = []
        next.lastSnapshotUpload = nil
        next.xpAttestationOutboxByWorkoutID = [:]
        next.standardNightsFrom = standing == .following ? nil
            : RecoveryEnergyCarryOver.standardNightsFrom(start: start, schedule: schedule, timeZone: timeZone)
        next.healthKitAnchor = nil
        next.sleepSamplesByID = [:]
        next.sleepAuthoritativeReadPending = sleepRecoveryEnabled
        // Only a device that counts sleep reads it, so nothing would clear this.
        next.lastSleepRefreshFailed = false

        // A brand-new ledger has shown the player nothing, so nothing is kept.
        let hasShown = revision > 0 && (carriedStart != nil || !events.isEmpty)
        // A workout the reading missed is added again after this start, so it
        // is neither a difference between the two nor a row of the past.
        let shown = hasShown ? try balance(sharedWith: reading) : nil
        // After a workout is priced again, the reading can be an older one.
        var rows = (pastRows ?? []).filter { $0.at <= start.asOf }
        if hasShown {
            rows += try RecoveryEnergyLedger.replay(events(sharedWith: reading), schedule: self.schedule,
                                                    startingBalance: carriedStart?.balance).entries
                .filter { $0.effectiveAt <= start.asOf }
                .map { .init(id: $0.id, kind: .change, at: $0.effectiveAt, balanceBefore: $0.balanceBefore,
                             balanceAfter: $0.balanceAfter, entry: $0) }
        }
        if shown != start.balance {
            rows.append(.init(id: "start:\(start.snapshotID)", kind: shown == nil ? .carriedOver : .updated,
                              at: start.asOf, balanceBefore: shown, balanceAfter: start.balance, entry: nil))
        }
        next.pastRows = Array(rows.suffix(Self.maximumPastRows))
        return next
    }
}
