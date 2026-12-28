@preconcurrency import CoreBluetooth
import Foundation
import IronroadCore

/// The rowing machine's radio, by Apple's Core Bluetooth. Everything is on the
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

    @MainActor private enum Name {
        private static func concept2(_ part: String) -> CBUUID { CBUUID(string: "CE06\(part)-43E5-11E4-916C-0800200C9A66") }

        static let rowing = concept2("0030"), concept2s = [rowing, concept2("0000"), concept2("0010")]
        static let general = concept2("0031"), status1 = concept2("0032"), status2 = concept2("0033"), rate = concept2("0034")
        /// The common standard for gym machines.
        static let fitness = CBUUID(string: "1826"), rower = CBUUID(string: "2AD1")

        static let messages: [CBUUID: MachineCharacteristic] = [general: .pm5General, status1: .pm5Status1, status2: .pm5Status2, rower: .rowerData]
        /// The message whose arrival means that the machine is joined.
        static let firsts = [general, rower]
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
            guard isOn else { return }
            central?.scanForPeripherals(withServices: Name.concept2s + [Name.fitness], options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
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
    private func fail(_ peripheral: CBPeripheral) { onInput?(.failed(peripheral.identifier)) }
}

extension BluetoothMachineLink: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        // Off, Core Bluetooth forgets every machine it gave.
        if central.state != .poweredOn { (heard, mine) = ([:], nil) }
        sayState()
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        heard[peripheral.identifier] = peripheral
        onHeard?(HeardMachine(id: peripheral.identifier, name: advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name,
                              isConcept2: services.contains(where: Name.concept2s.contains), signal: rssi.intValue))
        onInput?(.heard(peripheral.identifier))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard isMine(peripheral) else { return central.cancelPeripheralConnection(peripheral) }
        peripheral.discoverServices([Name.rowing, Name.fitness])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        if isMine(peripheral) { fail(peripheral) }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?) {
        if isMine(peripheral) { onInput?(.dropped(peripheral.identifier)) }
    }
}

extension BluetoothMachineLink: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        guard isMine(peripheral) else { return }
        // Concept2's own figures are finer, so the common ones are only for a machine without them.
        if let rowing = peripheral.services?.first(where: { $0.uuid == Name.rowing }) {
            peripheral.discoverCharacteristics([Name.general, Name.status1, Name.status2, Name.rate], for: rowing)
        } else if let fitness = peripheral.services?.first(where: { $0.uuid == Name.fitness }) {
            peripheral.discoverCharacteristics([Name.rower], for: fitness)
        } else {
            fail(peripheral)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        guard isMine(peripheral) else { return }
        let found = service.characteristics ?? []
        guard found.contains(where: { Name.firsts.contains($0.uuid) }) else {
            let fitness = peripheral.services?.first { $0.uuid == Name.fitness }
            guard service.uuid == Name.rowing, let fitness else { return fail(peripheral) }
            return peripheral.discoverCharacteristics([Name.rower], for: fitness)
        }
        for message in found where Name.messages[message.uuid] != nil { peripheral.setNotifyValue(true, for: message) }
        // With no answer, or a no, the figures come twice a second instead of four times.
        if let rate = found.first(where: { $0.uuid == Name.rate }), rate.properties.contains(.write) {
            peripheral.writeValue(Name.quarterSecond, for: rate, type: .withResponse)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard isMine(peripheral), Name.firsts.contains(characteristic.uuid) else { return }
        if characteristic.isNotifying { onInput?(.linked(peripheral.identifier)) } else { fail(peripheral) }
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
