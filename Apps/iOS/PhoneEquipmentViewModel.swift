import IronroadCore
import Foundation

@MainActor
final class PhoneEquipmentViewModel: ObservableObject {
    @Published private(set) var state: EquipmentStatePayload
    @Published private(set) var hasLoadedOnce = false
    @Published private(set) var isLoading = false
    @Published private(set) var isUpdating = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var lastSuccessfulReadStartedAt: Date?

    private let settings: ConnectionSettings?
    private var generation = 0
    private var loadedConfigurationVersion: Int?
    private var activeMutationConfigurationVersion: Int?

    init(settings: ConnectionSettings) {
        self.settings = settings
        state = .empty
    }

    private init(state: EquipmentStatePayload) {
        settings = nil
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
            state = .empty
            hasLoadedOnce = false
            errorMessage = nil
            loadedConfigurationVersion = configurationVersion
            lastSuccessfulReadStartedAt = nil
        }
        guard let configuration = settings.configuration else {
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
            let payload = try await client(
                url: configuration.url,
                readKey: configuration.key,
                appWriteKey: nil
            ).equipment()
            guard currentGeneration == generation,
                  configurationVersion == settings.configurationVersion,
                  Self.matches(
                    settings.configuration,
                    url: configuration.url,
                    key: configuration.key
                  )
            else { return }
            state = payload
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
        guard let item = item(copyID: copyID) else { return }
        await mutate { client in
            try await client.updateEquipment(slot: item.item.slot, itemID: item.item.id, copyID: copyID)
        }
    }

    func unequip(slot: EquipmentSlot) async {
        await mutate { client in
            try await client.updateEquipment(slot: slot, itemID: nil)
        }
    }

    func discard(copyID: String) async {
        await mutate { client in
            try await client.discardEquipment(copyID: copyID)
        }
    }

    private func mutate(
        _ call: @escaping (SkillsAPIClient) async throws -> EquipmentStatePayload
    ) async {
        guard let settings else { return }
        guard !isUpdating else { return }
        let configurationVersion = settings.configurationVersion
        guard loadedConfigurationVersion == configurationVersion else {
            state = .empty
            hasLoadedOnce = false
            await refresh()
            return
        }
        guard let readConfiguration = settings.configuration else {
            generation &+= 1
            state = .empty
            hasLoadedOnce = false
            errorMessage = SkillsAPIError.notConfigured.errorDescription
            return
        }
        guard let writeConfiguration = settings.writeConfiguration,
              writeConfiguration.url == readConfiguration.url else {
            errorMessage = SkillsAPIError.writeNotConfigured.errorDescription
            return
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
            else { return }
            state = payload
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

    private func client(
        url: URL,
        readKey: String,
        appWriteKey: String?
    ) -> SkillsAPIClient {
        SkillsAPIClient(
            baseURL: url,
            readKey: readKey,
            appWriteKey: appWriteKey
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
