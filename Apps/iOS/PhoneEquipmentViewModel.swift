import IronroadCore
import Foundation

struct PhoneEquipmentAcceptedRead: Sendable {
    let payload: EquipmentStatePayload
    let identity: ReadRequestIdentity
    let updatedAt: Date
}

@MainActor
final class PhoneEquipmentViewModel: ObservableObject {
    @Published private(set) var state: EquipmentStatePayload
    @Published private(set) var hasLoadedOnce = false
    @Published private(set) var isLoading = false
    @Published private(set) var isUpdating = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var lastSuccessfulReadStartedAt: Date?
    @Published private(set) var acceptedRead: PhoneEquipmentAcceptedRead?
    @Published private(set) var lastSmallCelebration: SmallCelebrationNotice?

    private let settings: ConnectionSettings?
    private var generation = 0
    private var loadedConfigurationVersion: Int?
    private var activeMutationConfigurationVersion: Int?
    private let transport: SkillsAPIClient.Transport?
    private let request: ((URL, String) async throws -> EquipmentStatePayload)?
    private let feedback: CelebrationFeedbackPlaying
    /// Called after every Barbell equip or unequip, whatever the outcome. Equipping the Barbell
    /// makes the server take a worn bag weapon and shield off, so the bag read must follow.
    var onBarbellWriteFinished: (@MainActor () async -> Void)?

    init(settings: ConnectionSettings, request: ((URL, String) async throws -> EquipmentStatePayload)? = nil,
         transport: SkillsAPIClient.Transport? = nil,
         feedback: CelebrationFeedbackPlaying = CelebrationFeedback.shared) {
        self.feedback = feedback
        self.settings = settings
        self.request = request
        self.transport = transport
        state = .empty
    }

    private init(state: EquipmentStatePayload) {
        settings = nil
        request = nil
        transport = nil
        feedback = CelebrationFeedback.shared
        self.state = state
        hasLoadedOnce = true
    }

    static func preview(equipped: Bool = true) -> PhoneEquipmentViewModel {
        PhoneEquipmentViewModel(state: EquipmentStatePayload(items: [
            OwnedEquipmentItemPayload(
                item: EquipmentCatalog.ironboundBarbell,
                sourceWorkoutID: "preview-workout",
                acquiredAt: Date(timeIntervalSince1970: 1_788_000_000),
                isEquipped: equipped
            )
        ]))
    }

    var inventoryReady: Bool {
        hasLoadedOnce && (settings == nil || loadedConfigurationVersion == settings?.configurationVersion)
    }

    func item(copyID: String) -> OwnedEquipmentItemPayload? {
        state.items.first { $0.id == copyID }
    }

    var equippedWeapon: OwnedEquipmentItemPayload? {
        state.equippedItem(in: .weapon)
    }

    func refresh() async {
        guard let settings else { return }
        let configurationVersion = settings.configurationVersion

        // A configuration transition takes priority over an in-flight write.
        // A same-configuration lifecycle refresh waits for that write so an
        // earlier GET cannot visually undo a successful equip response.
        if isUpdating {
            guard activeMutationConfigurationVersion != configurationVersion
            else { return }
            generation &+= 1
            isUpdating = false
            activeMutationConfigurationVersion = nil
        }

        generation &+= 1
        let currentGeneration = generation
        let requestStartedAt = Date()
        if loadedConfigurationVersion != configurationVersion {
            lastSmallCelebration = nil
            acceptedRead = nil
            state = .empty
            hasLoadedOnce = false
            errorMessage = nil
            loadedConfigurationVersion = configurationVersion
            lastSuccessfulReadStartedAt = nil
        }
        guard let configuration = settings.configuration else {
            acceptedRead = nil
            state = .empty
            hasLoadedOnce = false
            errorMessage = SkillsAPIError.notConfigured.errorDescription
            isLoading = false
            return
        }
        isLoading = true
        defer {
            if currentGeneration == generation { isLoading = false }
        }
        do {
            let payload: EquipmentStatePayload
            if let request { payload = try await request(configuration.url, configuration.key) }
            else { payload = try await client(url: configuration.url, readKey: configuration.key, appWriteKey: nil).equipment() }
            guard currentGeneration == generation,
                  configurationVersion == settings.configurationVersion,
                  Self.matches(
                    settings.configuration,
                    url: configuration.url,
                    key: configuration.key
                  )
            else { return }
            try ReadPayloadValidation.equipment(payload)
            state = payload
            acceptedRead = .init(payload: payload, identity: .current(settings), updatedAt: Date())
            lastSuccessfulReadStartedAt = requestStartedAt
            hasLoadedOnce = true
            errorMessage = nil
        } catch {
            guard currentGeneration == generation,
                  configurationVersion == settings.configurationVersion
            else { return }
            errorMessage = message(for: error)
        }
    }

    func equip(copyID: String) async {
        guard let settings, let item = item(copyID: copyID), !item.isEquipped else { return }
        let identity = ReadRequestIdentity.current(settings)
        let readConfiguration = settings.configuration
        let writeConfiguration = settings.writeConfiguration
        let confirmed = await mutate { client in
            try await client.updateEquipment(slot: item.item.slot, itemID: item.item.id, copyID: copyID)
        }
        if confirmed, let readConfiguration, let writeConfiguration,
           identity == .current(settings), acceptedRead?.identity == identity,
           Self.matches(settings.configuration, url: readConfiguration.url, key: readConfiguration.key),
           Self.matches(settings.writeConfiguration, url: writeConfiguration.url, key: writeConfiguration.key),
           acceptedRead?.payload == state,
           let equipped = state.items.first(where: { $0.copyID == copyID && $0.isEquipped }) {
            feedback.celebrate(.small)
            lastSmallCelebration = .equipped(item: equipped.item, configurationVersion: identity.configurationVersion)
        }
        await onBarbellWriteFinished?()
    }

    func unequip(slot: EquipmentSlot) async {
        await mutate { client in
            try await client.updateEquipment(slot: slot, itemID: nil)
        }
        await onBarbellWriteFinished?()
    }

    func discard(copyID: String) async {
        await mutate { client in
            try await client.discardEquipment(copyID: copyID)
        }
    }

    /// True only when the server's answer was accepted and applied.
    @discardableResult
    private func mutate(
        _ call: @escaping (SkillsAPIClient) async throws -> EquipmentStatePayload
    ) async -> Bool {
        guard let settings else { return false }
        guard !isUpdating else { return false }
        let configurationVersion = settings.configurationVersion
        guard loadedConfigurationVersion == configurationVersion else {
            acceptedRead = nil
            state = .empty
            hasLoadedOnce = false
            await refresh()
            return false
        }
        guard let readConfiguration = settings.configuration else {
            acceptedRead = nil
            generation &+= 1
            state = .empty
            hasLoadedOnce = false
            errorMessage = SkillsAPIError.notConfigured.errorDescription
            return false
        }
        guard let writeConfiguration = settings.writeConfiguration,
              writeConfiguration.url == readConfiguration.url else {
            errorMessage = SkillsAPIError.writeNotConfigured.errorDescription
            return false
        }

        generation &+= 1
        let currentGeneration = generation
        let requestStartedAt = Date()
        isLoading = false
        isUpdating = true
        activeMutationConfigurationVersion = configurationVersion
        defer {
            if currentGeneration == generation {
                isUpdating = false
                activeMutationConfigurationVersion = nil
            }
        }
        do {
            let payload = try await call(client(
                url: readConfiguration.url,
                readKey: readConfiguration.key,
                appWriteKey: writeConfiguration.key
            ))
            guard currentGeneration == generation,
                  configurationVersion == settings.configurationVersion,
                  Self.matches(
                    settings.configuration,
                    url: readConfiguration.url,
                    key: readConfiguration.key
                  ),
                  Self.matches(
                    settings.writeConfiguration,
                    url: writeConfiguration.url,
                    key: writeConfiguration.key
                  )
            else { return false }
            try ReadPayloadValidation.equipment(payload)
            state = payload
            acceptedRead = .init(payload: payload, identity: .current(settings), updatedAt: Date())
            lastSuccessfulReadStartedAt = requestStartedAt
            hasLoadedOnce = true
            errorMessage = nil
            return true
        } catch {
            guard currentGeneration == generation,
                  configurationVersion == settings.configurationVersion
            else { return false }
            errorMessage = message(for: error)
            return false
        }
    }

    private func client(
        url: URL,
        readKey: String,
        appWriteKey: String?
    ) -> SkillsAPIClient {
        SkillsAPIClient(
            baseURL: url,
            readKey: readKey,
            appWriteKey: appWriteKey,
            transport: transport
        )
    }

    private static func matches(
        _ configuration: (url: URL, key: String)?,
        url: URL,
        key: String
    ) -> Bool {
        configuration?.url == url && configuration?.key == key
    }

    private func message(for error: Error) -> String {
        (error as? SkillsAPIError)?.errorDescription ?? error.localizedDescription
    }
}
