@preconcurrency import CoreBluetooth
import Foundation

/// What comes over Bluetooth. A peer is one device, for as long as it stays.
enum NearbyEvent: Equatable {
    /// It listens, and takes this many bytes at once.
    case joined(UUID, limit: Int)
    case piece(UUID, Data)
    case left(UUID)
}

/// One end of the way between two of a player's devices in the same room. It
/// carries pieces and knows nothing of what they say or whose they are.
@MainActor
protocol NearbyRadio: AnyObject {
    /// Asks for Bluetooth the first time, so it is only called for a player who has turned this on.
    func start(_ hear: @escaping (NearbyEvent) -> Void)
    /// What was given to it before still goes.
    func stop()
    /// Takes the place of whatever still waits for that peer: only the newest counts.
    func send(_ pieces: [Data], to peer: UUID)
    /// Not one of ours. It is let go, and left alone for some minutes.
    func dismiss(_ peer: UUID)
}

/// The services, which have no name and say nothing of whose they are. Whoever is found has the first part and whoever looks the other.
@MainActor
enum NearbyService {
    /// An iPhone is found, by an iPad.
    static let phone = CBUUID(string: "52A80547-9C5B-47F1-A10E-0A7A2C5EC19E")
    /// An iPad is found, by a Watch, which cannot itself be found.
    static let pad = CBUUID(string: "7B0D2F6A-41C3-4E58-9A6D-3C1E8F5B9A27")
    /// From the one that looks.
    static let states = CBUUID(string: "CC8F5721-423C-44A4-9712-0E8FC9F5E5B1")
    /// From the one that is found.
    static let pulses = CBUUID(string: "F8A33B23-0203-45E0-9B19-B15967BA2B74")
}

// MARK: - The end that is found

#if os(iOS)
/// An iPhone's, which can be found while it is locked in a pocket, or an iPad's.
@MainActor
final class BluetoothHost: NSObject, NearbyRadio {
    private var manager: CBPeripheralManager?
    private var hear: ((NearbyEvent) -> Void)?
    private var pulses: CBMutableCharacteristic?
    private var centrals: [UUID: CBCentral] = [:]
    private var waiting: [(peer: UUID, piece: Data)] = []
    private let service: CBUUID
    /// Ending, once the last word is out.
    private var closing: Task<Void, Never>?

    init(_ service: CBUUID = NearbyService.phone) { self.service = service }

    func start(_ hear: @escaping (NearbyEvent) -> Void) {
        self.hear = hear
        closing?.cancel()
        closing = nil
        guard manager == nil else {
            // It was ending, and whoever listened still does.
            for central in centrals.values { hear(.joined(central.identifier, limit: central.maximumUpdateValueLength)) }
            return
        }
        // With the identifier iOS starts the app again for an iPad, had it been ended to make room.
        manager = CBPeripheralManager(delegate: self, queue: .main,
                                      options: service == NearbyService.phone
                                          ? [CBPeripheralManagerOptionRestoreIdentifierKey: "uk.co.ollie.ironroad.nearby-heart"]
                                          : [CBPeripheralManagerOptionShowPowerAlertKey: false])
    }

    func stop() {
        guard service == NearbyService.pad, !centrals.isEmpty else { return close() }
        // A Watch is told that the workout is over before it is let go.
        hear = nil
        closing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self?.close() }
        }
    }

    private func close() {
        closing = nil
        if manager?.state == .poweredOn {
            manager?.stopAdvertising()
            manager?.removeAllServices()
        }
        manager?.delegate = nil
        (manager, pulses, hear) = (nil, nil, nil)
        centrals = [:]
        waiting = []
    }

    func send(_ pieces: [Data], to peer: UUID) {
        waiting.removeAll { $0.peer == peer }
        waiting += pieces.map { (peer: peer, piece: $0) }
        pump()
    }

    /// An iPhone cannot end what an iPad began. It is told nothing, which is enough.
    func dismiss(_ peer: UUID) { waiting.removeAll { $0.peer == peer } }

    private func pump() {
        guard let manager, let pulses else { return }
        while let next = waiting.first {
            // Full: `peripheralManagerIsReady` goes on.
            if let central = centrals[next.peer], !manager.updateValue(next.piece, for: pulses, onSubscribedCentrals: [central]) { return }
            waiting.removeFirst()
        }
    }

    private func join(_ central: CBCentral) {
        centrals[central.identifier] = central
        hear?(.joined(central.identifier, limit: central.maximumUpdateValueLength))
    }

    private func leave(_ peer: UUID) {
        guard centrals.removeValue(forKey: peer) != nil else { return }
        waiting.removeAll { $0.peer == peer }
        hear?(.left(peer))
    }

    private func advertise() {
        guard let manager, !manager.isAdvertising else { return }
        manager.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [service]])
    }
}

extension BluetoothHost: @preconcurrency CBPeripheralManagerDelegate {
    func peripheralManager(_ peripheral: CBPeripheralManager, willRestoreState dict: [String: Any]) {
        let services = dict[CBPeripheralManagerRestoredStateServicesKey] as? [CBMutableService] ?? []
        pulses = services.first { $0.uuid == service }?.characteristics?
            .first { $0.uuid == NearbyService.pulses } as? CBMutableCharacteristic
    }

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        guard peripheral.state == .poweredOn else {
            pulses = nil
            for peer in Array(centrals.keys) { leave(peer) }
            return
        }
        // Taken up again as iOS kept it.
        if let pulses {
            for central in pulses.subscribedCentrals ?? [] { join(central) }
            return advertise()
        }
        peripheral.removeAllServices()
        let states = CBMutableCharacteristic(type: NearbyService.states, properties: .write, value: nil, permissions: .writeable)
        let pulses = CBMutableCharacteristic(type: NearbyService.pulses, properties: .notify, value: nil, permissions: .readable)
        let service = CBMutableService(type: self.service, primary: true)
        service.characteristics = [states, pulses]
        self.pulses = pulses
        peripheral.add(service)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: (any Error)?) {
        if error == nil { advertise() }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        join(central)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        leave(central.identifier)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        for request in requests where request.characteristic.uuid == NearbyService.states && request.offset == 0 {
            if let piece = request.value { hear?(.piece(request.central.identifier, piece)) }
        }
        // One answer stands for them all.
        if let first = requests.first { peripheral.respond(to: first, withResult: .success) }
    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) { pump() }
}

#endif

// MARK: - The end that looks

/// An iPad's, which looks for as long as a workout goes on, or a Watch's.
@MainActor
final class BluetoothSeeker: NSObject, NearbyRadio {
    private struct Found {
        let peripheral: CBPeripheral
        /// Nil until it listens to us and we to it.
        var states: CBCharacteristic?
        var waiting: [Data] = []
        var isWriting = false
        var isJoined: Bool { states != nil }
    }

    /// In a full gym there may be other players' iPhones, and an iPad holds only so many at once.
    private static let most = 6
    private let service: CBUUID

    init(_ service: CBUUID = NearbyService.phone) { self.service = service }

    private var manager: CBCentralManager?
    private var hear: ((NearbyEvent) -> Void)?
    /// Kept here, because nothing else keeps them.
    private var found: [UUID: Found] = [:]
    private var dismissed: Set<UUID> = []
    /// Ending, as soon as the last word is out.
    private var closing: Task<Void, Never>?

    func start(_ hear: @escaping (NearbyEvent) -> Void) {
        close()
        self.hear = hear
        dismissed = []
        if manager == nil {
            manager = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        } else {
            look()
        }
    }

    func stop() {
        hear = nil
        if manager?.state == .poweredOn { manager?.stopScan() }
        guard found.values.contains(where: { $0.isWriting || !$0.waiting.isEmpty }) else { return close() }
        closing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self?.close() }
        }
    }

    func send(_ pieces: [Data], to peer: UUID) {
        found[peer]?.waiting = pieces
        pump(peer)
    }

    func dismiss(_ peer: UUID) {
        dismissed.insert(peer)
        drop(peer)
        look()
        // It may have been ours, before its key had come.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(300))
            guard let self else { return }
            dismissed.remove(peer)
            look()
        }
    }

    private func close() {
        closing?.cancel()
        closing = nil
        for peer in Array(found.keys) { drop(peer) }
    }

    private func drop(_ peer: UUID) {
        guard let gone = found.removeValue(forKey: peer), manager?.state == .poweredOn else { return }
        manager?.cancelPeripheralConnection(gone.peripheral)
    }

    /// Looking again also finds one it has found before.
    private func look() {
        guard let manager, manager.state == .poweredOn, hear != nil else { return }
        manager.scanForPeripherals(withServices: [service])
    }

    private func pump(_ peer: UUID) {
        guard var next = found[peer], let states = next.states, !next.isWriting else { return }
        guard !next.waiting.isEmpty else {
            if closing != nil { close() }
            return
        }
        let piece = next.waiting.removeFirst()
        next.isWriting = true
        found[peer] = next
        next.peripheral.writeValue(piece, for: states, type: .withResponse)
    }

    private func join(_ peripheral: CBPeripheral, through pulses: CBCharacteristic) {
        let peer = peripheral.identifier
        guard found[peer]?.isJoined == false,
              let states = pulses.service?.characteristics?.first(where: { $0.uuid == NearbyService.states }) else { return }
        found[peer]?.states = states
        // One write at a time, each no longer than goes in one go.
        hear?(.joined(peer, limit: peripheral.maximumWriteValueLength(for: .withoutResponse)))
    }

    private func lost(_ peer: UUID) {
        guard let gone = found.removeValue(forKey: peer) else { return }
        if gone.isJoined { hear?(.left(peer)) }
        if closing != nil { close() }
        look()
    }
}

extension BluetoothSeeker: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn { return look() }
        for peer in Array(found.keys) { lost(peer) }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let peer = peripheral.identifier
        guard hear != nil, found[peer] == nil, !dismissed.contains(peer), found.count < Self.most else { return }
        found[peer] = Found(peripheral: peripheral)
        peripheral.delegate = self
        central.connect(peripheral)
        // iOS itself never gives up on one that has walked off.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard let self else { return }
            guard let slow = found[peer], slow.peripheral === peripheral, !slow.isJoined else { return }
            drop(peer)
            look()
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) { peripheral.discoverServices([service]) }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) { lost(peripheral.identifier) }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?) {
        lost(peripheral.identifier)
    }
}

extension BluetoothSeeker: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == self.service }) else { return }
        peripheral.discoverCharacteristics([NearbyService.states, NearbyService.pulses], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        guard let pulses = service.characteristics?.first(where: { $0.uuid == NearbyService.pulses }) else { return }
        peripheral.setNotifyValue(true, for: pulses)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: (any Error)?) {
        if characteristic.isNotifying { join(peripheral, through: characteristic) }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard error == nil, characteristic.uuid == NearbyService.pulses, let piece = characteristic.value else { return }
        // Its first word may come before iOS says that we are listening.
        join(peripheral, through: characteristic)
        hear?(.piece(peripheral.identifier, piece))
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        let peer = peripheral.identifier
        found[peer]?.isWriting = false
        // The rest of a broken message is worth nothing. The next is whole.
        if error != nil { found[peer]?.waiting = [] }
        pump(peer)
    }

    /// The player has turned it off on the iPhone.
    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        guard invalidatedServices.contains(where: { $0.uuid == service }), let manager else { return }
        manager.cancelPeripheralConnection(peripheral)
    }
}
