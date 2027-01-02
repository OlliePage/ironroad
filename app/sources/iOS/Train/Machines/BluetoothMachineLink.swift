@preconcurrency import CoreBluetooth
import Foundation
import IronroadCore

/// A gym machine's radio, by Apple's Core Bluetooth. Everything is on the
/// main queue, and nothing is worked out here.
///
/// It reads and never steers. The one thing it ever writes is how often a
/// Concept2 is to send its figures (`Name.rate`). It never asks for `CE06003D`,
/// which freezes older monitors.
@MainActor
final class BluetoothMachineLink: NSObject, MachineLink {
    var onInput: ((MachineLinkInput) -> Void)?
    var onHeard: ((HeardMachine) -> Void)?
    var onPacket: ((MachinePacket) -> Void)?
    var kind = MachineKind.rowing

    @MainActor private enum Name {
        private static func concept2(_ part: String) -> CBUUID { CBUUID(string: "CE06\(part)-43E5-11E4-916C-0800200C9A66") }

        static let rowing = concept2("0030"), concept2s = [rowing, concept2("0000"), concept2("0010")]
        static let general = concept2("0031"), status1 = concept2("0032"), status2 = concept2("0033"), rate = concept2("0034")
        /// The common standard for gym machines.
        static let fitness = CBUUID(string: "1826")
        static let treadmill = CBUUID(string: "2ACD"), rower = CBUUID(string: "2AD1"), bike = CBUUID(string: "2AD2")
        static let commons = [treadmill, rower, bike]

        static let messages: [CBUUID: MachineCharacteristic] = [
            general: .pm5General, status1: .pm5Status1, status2: .pm5Status2, treadmill: .treadmillData, rower: .rowerData, bike: .bikeData,
        ]
        /// The common standard's figures of what the player is about to do.
        static func common(_ kind: MachineKind) -> CBUUID {
            switch kind {
            case .running: treadmill
            case .cycling: bike
            case .rowing, .skiing: rower
            }
        }
        /// One reading every 250 ms.
        static let quarterSecond = Data([0x02])
    }

    private var central: CBCentralManager?
    /// Those heard, kept because Core Bluetooth does not keep them.
    private var heard: [UUID: CBPeripheral] = [:]
    /// The one asked for. Nothing any other says is passed on.
    private var mine: CBPeripheral?

    private var isOn: Bool { central?.state == .poweredOn }

    func perform(_ command: MachineLinkCommand) {
        switch command {
        case .startRadio:
            if central == nil {
                // Making it is what asks the player. Its answer comes as a change of state.
                central = CBCentralManager(delegate: self, queue: nil, options: [CBCentralManagerOptionShowPowerAlertKey: false])
            } else {
                sayState()
            }
        case .look:
            // For everything about, because some machines do not say what they are.
            look(for: nil)
        case .lookAgain:
            look(for: Name.concept2s + [Name.fitness])
        case .stopLooking:
            if isOn { central?.stopScan() }
        case .join(let id):
            ask(heard[id], id)
        case .rejoin(let id):
            ask(central?.retrievePeripherals(withIdentifiers: [id]).first ?? heard[id], id)
        case .leave(let id):
            guard let leaving = mine?.identifier == id ? mine : heard[id] else { return }
            if mine?.identifier == id { mine = nil }
            leaving.delegate = nil
            if isOn { central?.cancelPeripheralConnection(leaving) }
        }
    }

    private func look(for services: [CBUUID]?) {
        guard isOn else { return }
        central?.scanForPeripherals(withServices: services, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    /// Core Bluetooth goes on asking until the machine answers or it is told to stop.
    private func ask(_ machine: CBPeripheral?, _ id: UUID) {
        guard isOn, let machine else { return }
        // Asked for again while its figures are coming: they would only be turned on twice.
        if let mine, mine.identifier == id, mine === machine, mine.state == .connected { return }
        mine = machine
        machine.delegate = self
        central?.connect(machine)
    }

    private func sayState() {
        switch central?.state {
        case .poweredOn: onInput?(.ready)
        case .poweredOff, .resetting: onInput?(.blocked(.bluetoothOff))
        case .unauthorized: onInput?(.blocked(.notAllowed))
        case .unsupported: onInput?(.blocked(.notSupported))
        // It is still finding out, and says so when it has.
        default: break
        }
    }

    private func isMine(_ peripheral: CBPeripheral) -> Bool { mine?.identifier == peripheral.identifier }
    private func fail(_ peripheral: CBPeripheral, _ miss: MachineMiss) { onInput?(.failed(peripheral.identifier, miss)) }
}

extension BluetoothMachineLink: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        // Off, Core Bluetooth forgets every machine it gave.
        if central.state != .poweredOn { (heard, mine) = ([:], nil) }
        sayState()
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        let said = advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data] ?? [:]
        // Some name the standard only beside what they say of themselves.
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []) + said.keys
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name
        // Somebody's earphones are none of our business, and nothing of them is kept.
        guard isMine(peripheral) || heard[peripheral.identifier] != nil || NearbyMachines.belongs(name: name, services: services.map(\.uuidString)) else { return }
        heard[peripheral.identifier] = peripheral
        onHeard?(HeardMachine(id: peripheral.identifier, name: name, isConcept2: services.contains(where: Name.concept2s.contains), signal: rssi.intValue,
                              kinds: said[Name.fitness].flatMap { NearbyMachines.kinds(called: [UInt8]($0)) }))
        onInput?(.heard(peripheral.identifier))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard isMine(peripheral) else { return central.cancelPeripheralConnection(peripheral) }
        peripheral.discoverServices([Name.rowing, Name.fitness])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        if isMine(peripheral) { fail(peripheral, .noAnswer) }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?) {
        if isMine(peripheral) { onInput?(.dropped(peripheral.identifier)) }
    }
}

extension BluetoothMachineLink: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        guard isMine(peripheral) else { return }
        let concept2 = peripheral.services?.first { $0.uuid == Name.rowing }, fitness = peripheral.services?.first { $0.uuid == Name.fitness }
        // Concept2's own figures are finer, so the common ones are only for a machine without them. It makes no treadmill.
        if let concept2, kind != .running {
            peripheral.discoverCharacteristics([Name.general, Name.status1, Name.status2, Name.rate], for: concept2)
        } else if let fitness {
            peripheral.discoverCharacteristics(Name.commons, for: fitness)
        } else {
            fail(peripheral, concept2 == nil ? .noFigures : .otherKind)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        guard isMine(peripheral) else { return }
        let found = service.characteristics ?? [], isCommon = service.uuid == Name.fitness, first = isCommon ? Name.common(kind) : Name.general
        guard found.contains(where: { $0.uuid == first }) else {
            if !isCommon, let fitness = peripheral.services?.first(where: { $0.uuid == Name.fitness }) {
                return peripheral.discoverCharacteristics(Name.commons, for: fitness)
            }
            return fail(peripheral, found.contains { Name.commons.contains($0.uuid) } ? .otherKind : .noFigures)
        }
        // One that is a treadmill and a bike in one tells only of what the player does on it.
        for message in found where Name.messages[message.uuid] != nil && (!isCommon || message.uuid == first) { peripheral.setNotifyValue(true, for: message) }
        // With no answer, or a no, the figures come twice a second instead of four times.
        if let rate = found.first(where: { $0.uuid == Name.rate }), rate.properties.contains(.write) {
            peripheral.writeValue(Name.quarterSecond, for: rate, type: .withResponse)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: (any Error)?) {
        // The message whose arrival means that the machine is joined.
        guard isMine(peripheral), [Name.general, Name.common(kind)].contains(characteristic.uuid) else { return }
        if characteristic.isNotifying { onInput?(.linked(peripheral.identifier)) } else { fail(peripheral, .noFigures) }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard isMine(peripheral), error == nil, let from = Name.messages[characteristic.uuid], let value = characteristic.value else { return }
        onPacket?(MachinePacket(from: from, bytes: [UInt8](value)))
    }

    /// Its figures are to be found again, as after a new joining.
    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        guard isMine(peripheral), invalidatedServices.contains(where: { [Name.rowing, Name.fitness].contains($0.uuid) }) else { return }
        peripheral.discoverServices([Name.rowing, Name.fitness])
    }
}
