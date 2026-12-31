import IronroadCore
import SwiftUI

@main
struct IronroadWatchApp: App {
    @WKApplicationDelegateAdaptor(IronroadWatchAppDelegate.self)
    private var appDelegate
    @StateObject private var settings: ConnectionSettings
    @StateObject private var viewModel: SkillGridViewModel
    @StateObject private var notifications: WatchNotificationCoordinator
    @StateObject private var workouts: WatchWorkoutHub
    @State private var train: WatchTrain
    @StateObject private var discoverySelection = EquipmentDiscoveryNotificationSelection.shared
    @State private var restSelection = WatchRestSelection.shared
    @StateObject private var noticePage = WatchNoticePageSelection.shared
    @State private var outcomePath: [WatchOutcomeDestination] = []
    /// Last night's Energy is over the launcher, or has yet to be looked for.
    @State private var morningIsDue = true
    @State private var connectionRecovery: WatchOutcomePresentation?
    @State private var connectionRecoveryScope: String?
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if DEBUG
        if WatchNotificationRetryProof.isRequested || EquipmentArtProof.isRequested || EquipmentDiscoveryProof.isRequested || WatchMasterProof.screen != nil {
            let settings = WatchMasterProof.settings()
            let notifications: WatchNotificationCoordinator
            if WatchCelebrationOutcomeProof.isRequested {
                notifications = WatchCelebrationOutcomeProof.coordinator()
            } else if WatchCelebrationNotificationProof.isRequested {
                notifications = WatchCelebrationNotificationProof.coordinator
            } else if WatchOutingProof.isRequested {
                notifications = WatchOutingProof.coordinator(settings)
            } else {
                notifications = WatchNotificationCoordinator.shared
            }
            if !WatchOutingProof.isRequested && !WatchCelebrationOutcomeProof.isRequested && !WatchCelebrationNotificationProof.isRequested && !WatchNotificationRetryProof.isRequested && !EquipmentArtProof.isRequested && !EquipmentDiscoveryProof.isRequested {
                notifications.configure(settings: settings, retryImmediately: false)
            }
            let hub = WatchMasterProof.hub(settings: settings, notifications: notifications)
            _settings = StateObject(wrappedValue: settings)
            _viewModel = StateObject(wrappedValue: hub.skills)
            _notifications = StateObject(wrappedValue: notifications)
            _workouts = StateObject(wrappedValue: hub)
            _train = State(initialValue: WatchTrainProof.make() ?? WatchTrain.live(settings: settings, notifications: notifications, hub: hub))
            _outcomePath = State(initialValue: WatchMasterProof.path)
            return
        }
        #endif
        let settings = ConnectionSettings()
        let notifications = WatchNotificationCoordinator.shared
        notifications.configure(settings: settings)
        var viewModel = SkillGridViewModel(settings: settings)
        #if DEBUG
        if CommandLine.arguments.contains("--watch-lamp-ritual-review") { viewModel = SkillGridViewModel.lampRitualReview() }
        #endif
        _settings = StateObject(wrappedValue: settings)
        _viewModel = StateObject(wrappedValue: viewModel)
        _notifications = StateObject(wrappedValue: notifications)
        let hub = WatchWorkoutHub(settings: settings, notifications: notifications, skills: viewModel, publishesComplications: true)
        let train = WatchTrain.live(settings: settings, notifications: notifications, hub: hub)
        IronroadWatchAppDelegate.train = train
        _workouts = StateObject(wrappedValue: hub)
        _train = State(initialValue: train)
    }

    /// Last night's Energy comes up over the launcher and nowhere else.
    private var mayShowMorning: Bool {
        outcomePath.isEmpty && scenePhase == .active && notifications.presentedOutcome == nil && !train.isBusy
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if WatchNotificationRetryProof.isRequested {
                WatchNotificationRetryProof()
            } else if WatchPetProof.isRequested {
                WatchPetProof(coordinator: notifications)
            } else if EquipmentArtProof.isRequested {
                EquipmentArtProof()
            } else if EquipmentDiscoveryProof.isRequested {
                NavigationStack {
                    WatchEquipmentDiscoveryScreen(settings: settings, actions: workouts.actions, reread: {})
                }
            } else {
                rootScreen.overlay(alignment: .bottomTrailing) { WatchOutingProofSignal() }
            }
            #else
            rootScreen
            #endif
        }
        WKNotificationScene(controller: WatchLevelUpNotificationController.self,
                            category: WorkoutOutcomeCategoryIdentifier.levelUp.rawValue)
    }

    private var rootScreen: some View {
            NavigationStack(path: $outcomePath) {
                WatchWorkoutsRootScreen(
                    settings: settings,
                    notifications: notifications,
                    hub: workouts,
                    showsTrain: train.isOffered,
                    onConnect: { connectionRecovery = nil; outcomePath = [.connection] }
                )
                .navigationDestination(for: WatchOutcomeDestination.self) { destination in
                    Group {
                    switch destination {
                    #if DEBUG
                    case .proof(let screen):
                        if screen == "notification", let preview = WatchMasterProof.notificationPreview {
                            ScrollView { WatchLevelUpNotificationCard(preview: preview) }
                        } else if screen == "levelup" {
                            ScrollView { WatchLevelUpDialog(gain: .init(subject: .skill(.chest), before: 29, after: 30,
                                congratulations: "Congratulations!", newLevel: "Your Chest level is now 30.")) }
                        } else if screen.hasPrefix("levels-lost-") {
                            WatchLevelsLostPage(lost: .review(String(screen.dropFirst(12))), isSettled: true, landed: {}, close: {})
                        } else if screen == "forge" {
                            ScrollView { KineticsRewardView(receipt: try! Kinetics.forge(xp: 26_000, bankedUnits: 0), animate: true) }
                        } else if screen == "receipt" {
                            WatchWorkoutDetailScreen(workoutID: "proof-push", settings: settings,
                                readModel: WatchMasterProof.detail(settings: settings))
                        } else if WatchBoxProof.isEntry {
                            WatchWorkoutDetailScreen(workoutID: WatchBoxProof.entryID, settings: settings, onResult: openResult,
                                readModel: WatchBoxProof.entry(settings: settings), hub: workouts)
                        } else if screen == "item" {
                            // Matches the copy id `WatchMasterProof`'s fixture equipment read
                            // actually returns ("\(item)@proof-push"), so the demo route still
                            // resolves a real owned copy rather than falling through to
                            // "item unavailable".
                            WatchEquipmentItemScreen(model: workouts.equipment,
                                itemID: "\(EquipmentItemID.ironboundBarbell.rawValue)@proof-push", gear: workouts.gear,
                                refresh: { await workouts.refreshEquipment() })
                        } else if let snapshot = viewModel.snapshots.first(where: { $0.skill == .shoulders }) {
                            // Shoulders has gear still to earn, so "Next to wear" names a piece.
                            WatchSkillDetailScreen(snapshot: snapshot, settings: settings,
                                readModel: WatchMasterProof.skillXP(snapshot.skill, settings: settings))
                        }
                    #endif
                    case .tab(.home):
                        WatchCharacterHomeScreen(skills: viewModel, history: workouts.history, equipment: workouts.equipment,
                            settings: settings, hub: workouts)
                    case .tab(.skills):
                        WatchSkillGridScreen(
                            viewModel: viewModel,
                            settings: settings,
                            configurationVersion: settings.configurationVersion,
                            refresh: { await workouts.refresh() }
                        )
                    case .connection:
                        WatchConnectionScreen(settings: settings, onSaved: didSaveConnection)
                    case .tab(.settings):
                        WatchSettingsScreen(settings: settings, notifications: notifications,
                            source: workouts.source, outings: workouts.outings, refresh: { await workouts.refresh() })
                    case .results:
                        WatchResultsScreen(settings: settings, notifications: notifications,
                            store: workouts.results, refresh: { await workouts.refresh() },
                            onConnection: { connectionRecovery = nil; outcomePath.append(.connection) })
                    case .tab(.adventureLog):
                        WatchWorkoutsListScreen(settings: settings, notifications: notifications,
                            hub: workouts, train: train, onWorkout: { outcomePath.append(.workout($0)) })
                    case .tab(.inventory):
                        WatchInventoryScreen(model: workouts.equipment, skills: viewModel, settings: settings,
                            bag: workouts.bag, gear: workouts.gear, lampRitual: workouts.lampRitual,
                            refresh: { await workouts.refreshEquipment() })
                    case .tab(.wornEquipment):
                        WatchEquipmentScreen(model: workouts.equipment, bag: workouts.bag, gear: workouts.gear,
                            refresh: { await workouts.refreshEquipment() })
                    case .tab(.quests):
                        WatchQuestsScreen(model: workouts.quests, visits: workouts.visits,
                            refresh: { await workouts.refresh() })
                    case .journey:
                        WatchJourneyScreen(skills: workouts.skills)
                    case .resources:
                        WatchResourcesScreen(settings: settings, character: workouts.character, skills: workouts.skills,
                            refresh: { await workouts.refresh() })
                    case .recovery:
                        WatchRecoveryScreen(settings: settings)
                    case .energy:
                        WatchEnergyDetailScreen(settings: settings)
                    case .whatsNew:
                        WatchWhatsNewScreen()
                    case .forecastToday:
                        WatchForecastTodayScreen(settings: settings)
                    case .tab(.wiki):
                        Text("The Wiki is available in Ironroad on iPhone.")
                            .navigationTitle("Ironroad")
                    case .tab(.train):
                        WatchTrainHost(train: train, leave: leaveTrain)
                    case .tab(.map), .tab(.bag):
                        Text("Map movement and battles are available in Ironroad on iPhone.")
                            .navigationTitle("Ironroad")
                    case .workout(let id):
                        WatchWorkoutDetailScreen(workoutID: id, settings: settings,
                            resultID: workouts.results.result(for: id)?.id, onResult: openResult, hub: workouts)
                            .id(ReadRequestIdentity.current(settings).scope + ":" + id)
                    case .trainBox(let dropID):
                        WatchBoxScreen(hub: workouts, box: workouts.box(dropID))
                            .id(ReadRequestIdentity.current(settings).scope + ":" + dropID)
                    case .box(let dropID, let entryID):
                        WatchBoxScreen(hub: workouts, box: workouts.box(dropID), entryID: entryID,
                            onInventory: { outcomePath.append(.tab(.inventory)) })
                            .id(ReadRequestIdentity.current(settings).scope + ":" + dropID)
                    case .discovery(let workoutID, let findID):
                        WatchEquipmentDiscoveryScreen(settings: settings, actions: workouts.actions, workoutID: workoutID,
                            initialID: findID, reread: { await workouts.reread([.equipment, .bag]) })
                            .id(ReadRequestIdentity.current(settings).scope + ":" + (findID ?? workoutID ?? "all"))
                    }
                    }
                    // A workout has the whole face, to the edge that its rest runs round.
                    .toolbar(navigationBar(for: destination), for: .navigationBar)
                }
            }
            .overlay { WatchMorningEnergyOverlay(settings: settings, mayShow: mayShowMorning, isDue: $morningIsDue) }
            .modifier(WatchSignInUpkeep(settings: settings))
            .modifier(WatchLevelsLostHost(skills: viewModel, mayPresent: scenePhase == .active && !train.isBusy
                && notifications.presentedOutcome == nil && WatchOutingResultPlace.isFree(outcomePath)
                && OpeningMoment.levelsLost.mayComeUp(waiting: mayShowMorning && morningIsDue ? [.morning] : [])))
            .sheet(item: $notifications.presentedOutcome) { presentation in
                NavigationStack {
                    WatchWorkoutOutcomeScreen(
                        presentation: presentation,
                        coordinator: notifications,
                        onAction: { captured in
                            guard let action = notifications.storedAction(for: captured) else { return }
                            notifications.presentedOutcome = nil
                            switch action {
                            case .viewLevels, .viewSkill:
                                // Repeated View levels keeps Skills open.
                                outcomePath = [.tab(.skills)]
                            case .viewWorkout, .openLoot:
                                if let id = captured.item.workoutOutcome?.workoutID {
                                    outcomePath = [.workout(id)]
                                } else { outcomePath = [.results] }
                            case .viewVisitor:
                                outcomePath = [.tab(.quests)]
                            case .viewEquipment:
                                outcomePath = [.discovery(workoutID: nil, findID: captured.item.id)]
                            case .viewBonusWeekend:
                                outcomePath = [.tab(.home)]
                            case .viewDiary:
                                // No diary board on the Watch yet (nt-diary-notices).
                                outcomePath = [.results]
                            case .viewPlan:
                                outcomePath = [.forecastToday]
                            }
                        },
                        onInventory: { captured in
                            guard notifications.isCurrentPresentation(captured) else { return }
                            notifications.presentedOutcome = nil
                            outcomePath = [.tab(.inventory)]
                        },
                        onConnection: { captured in
                            guard notifications.isCurrentRecovery(captured) else { return }
                            connectionRecovery = captured.presentation
                            connectionRecoveryScope = ReadRequestIdentity.current(settings).scope
                            notifications.presentedOutcome = nil
                            outcomePath = [.connection]
                        },
                        onWorkouts: { captured in
                            guard notifications.isCurrentRecovery(captured) else { return }
                            notifications.presentedOutcome = nil
                            outcomePath = []
                        },
                        hub: workouts
                    )
                }
            }
            // Ironroad is designed at one text size range (owner decision,
            // 4 October 2026); capped here so pushed destinations and the
            // outcome sheet hold their layouts too. The Watch's own default
            // is xLarge on 44 mm and larger cases, the size its screens were
            // drawn and approved at, so the cap sits there, not at the
            // iPhone's large.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .preferredColorScheme(.dark)
            .onOpenURL { url in
                let destination: WatchOutcomeDestination
                if let metric = WatchComplicationMetric.from(url: url) {
                    switch metric {
                    case .fitness: destination = .tab(.skills)
                    case .energy: destination = .energy
                    case .kinetics: destination = .journey
                    }
                } else if WatchSkillComplicationChoice.isLink(url) {
                    destination = .tab(.skills)
                } else { return }
                notifications.presentedOutcome = nil
                connectionRecovery = nil
                outcomePath = [destination]
            }
            // START on the iPhone opens this app, on the page that helps.
            .onChange(of: train.beside?.isHelping == true, initial: true) { _, isHelping in
                if isHelping { showHelping() }
            }
            .onChange(of: train.beside?.rowReturns?.drop?.runID) { _, runID in
                guard runID != nil, scenePhase == .active, !train.isBusy, train.beside?.isHelping != true,
                      outcomePath.isEmpty, notifications.presentedOutcome == nil else { return }
                outcomePath = [.tab(.train)]
            }
            .onChange(of: restSelection.tappedAt) { _, tapped in
                guard tapped != nil else { return }
                openTrain()
            }
            .onChange(of: discoverySelection.findID) { _, id in
                guard let id else { return }
                notifications.presentedOutcome = nil
                outcomePath = [.discovery(workoutID: nil, findID: id)]
                discoverySelection.clear()
            }
            .task {
                if let id = discoverySelection.findID {
                    outcomePath = [.discovery(workoutID: nil, findID: id)]
                    discoverySelection.clear()
                }
            }
            .onChange(of: noticePage.page) { _, page in
                guard let page else { return }
                notifications.presentedOutcome = nil
                outcomePath = [page]
                noticePage.clear()
                // Challenges may be open already, and would not read again by itself.
                if page == .tab(.quests) { Task { await workouts.visits.refresh() } }
            }
            .task { if restSelection.tappedAt != nil { openTrain() } }
            .task {
                #if DEBUG
                if WatchForecastDemo.tapped { noticePage.receive(.forecastToday) }
                #endif
                if let page = noticePage.page {
                    outcomePath = [page]
                    noticePage.clear()
                }
            }
            .task {
                #if DEBUG
                if WatchMasterProof.screen != nil {
                    workouts.setActive(true)
                    await workouts.refreshEquipment()
                    if WatchCelebrationOutcomeProof.isRequested, notifications.acceptedResult == nil {
                        await notifications.openResult(eventID: WatchCelebrationOutcomeProof.eventID)
                    }
                    return
                }
                #endif
                settings.requestPhoneConnectionSync()
                workouts.setActive(scenePhase == .active)
                if scenePhase == .active { await train.becameActive() }
                await notifications.refreshAuthorizationAndRegistration()
            }
            .onChange(of: scenePhase) { _, phase in
                workouts.setActive(phase == .active)
                if phase != .active { train.wentAway() }
                if phase == .background { notifications.didEnterBackground() }
                if phase == .active {
                    #if DEBUG
                    if WatchMasterProof.screen != nil { return }
                    #endif
                    settings.requestPhoneConnectionSync()
                    Task { await train.becameActive() }
                    Task { await notifications.refreshAuthorizationAndRegistration() }
                }
            }
            .onChange(of: workouts.outingResult) { _, item in
                // Now or not at all: opened later, it would come out of nowhere.
                guard let item else { return }
                workouts.outingResult = nil
                if WatchOutingResultPlace.isFree(outcomePath) { notifications.openArrived(item) }
            }
            .environment(\.watchOutingsTaken, workouts.outingsTaken)
            .modifier(WatchWardrobe(settings: settings, skills: viewModel, bag: workouts.bag))
            .onChange(of: settings.configurationVersion) { _, _ in
                // Retire navigation from the old account before handling the
                // latest automatically-synced iPhone configuration.
                didSaveConnection()
            }
            .onChange(of: settings.phoneSyncRevision) { _, _ in
                // An unchanged but freshly acknowledged companion reply still
                // refreshes the existing read owner; it never starts ingestion.
                guard scenePhase == .active else { return }
                Task { await workouts.refresh() }
            }
    }

    private func openTrain() {
        restSelection.tappedAt = nil
        guard train.isBusy else { return }
        notifications.presentedOutcome = nil
        outcomePath = [.tab(.train)]
    }

    /// Not over a result, a box or a page that the player has opened: TRAIN is one tap away.
    private func showHelping() {
        train.besideFace.opened()
        guard WatchOutingResultPlace.isFree(outcomePath), notifications.presentedOutcome == nil else { return }
        outcomePath = [.tab(.train)]
    }

    private func navigationBar(for destination: WatchOutcomeDestination) -> Visibility {
        switch destination {
        case .tab(.train): .hidden
        case .trainBox: .automatic // The closed chest has Back. The reveal fills the face.
        default: .visible
        }
    }

    /// Off a finished workout: to the box it brought while that is shut, and otherwise to the launcher.
    private func leaveTrain(_ outcome: WorkoutOutcomePayload?) {
        guard let outcome, workouts.boxes.box(for: outcome).button == .openBox,
              let dropID = SealedRewardReveal(reward: outcome.reward)?.dropID, outcome.workoutID != nil else {
            // RACE IT AGAIN: the page before its START is up already.
            if train.run?.page != .setUp { outcomePath = [] }
            return
        }
        outcomePath = [.tab(.train), .trainBox(dropID: dropID)]
    }

    private func openResult(_ eventID: String) {
        let expected = WatchOutcomeConnectionIdentity.current(settings)
        Task { await notifications.openResult(eventID: eventID, expectedConnection: expected) }
    }

    private func didSaveConnection() {
        let recovery = connectionRecovery
        let recoveryScope = connectionRecoveryScope
        connectionRecovery = nil
        connectionRecoveryScope = nil
        // A new key for the same player leaves their workout on the screen.
        let keepsTrain = outcomePath == [.tab(.train)] && train.isOfAccount(settings.accountScope)
        if !keepsTrain { outcomePath = [] }
        let expected = WatchOutcomeConnectionIdentity.current(settings)
        let currentScope = ReadRequestIdentity.current(settings).scope
        guard let recovery, settings.configuration != nil,
              recoveryScope == "unconfigured" || recoveryScope == currentScope else { return }
        // Initial setup may recover the selected notification, but an automatic
        // account switch must never replay a result from the previous account.
        switch recovery {
        case .connectionRequired(let id, let envelope), .unavailable(let id, let envelope):
            Task {
                guard notifications.presentedOutcome == nil else { return }
                await notifications.openResult(eventID: id, envelope: envelope, expectedConnection: expected)
            }
        case .canonical, .routeFallback: break
        }
    }
}

/// A wear or take-off rereads the bag before the next scheduled skills read.
private struct WatchWardrobe: ViewModifier {
    let settings: ConnectionSettings
    let skills: SkillGridViewModel
    @ObservedObject var bag: WatchBagReadModel

    func body(content: Content) -> some View {
        let skillRead = skills.acceptedRead
        let worn: [WornSlot: ItemID]?
        if settings.wardrobe.isEnabled, let outfit = bag.wardrobeOutfit,
           skillRead?.payload.wornBySlot == nil || outfit.readAt >= (skills.lastSuccessfulReadStartedAt ?? skillRead?.updatedAt ?? .distantPast) {
            worn = outfit.worn
        } else {
            worn = nil
        }
        return content.wardrobe(for: settings, body: skills.ownBody(worn: worn), bodyScope: skillRead?.identity.scope)
    }
}
