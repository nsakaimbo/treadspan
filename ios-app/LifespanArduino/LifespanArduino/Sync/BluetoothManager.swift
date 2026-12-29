import CoreBluetooth
import Observation
import Foundation

@MainActor
@Observable
final class BluetoothManager: NSObject {
    private static let deviceKey = "syncPeripheral"
    private static let automaticKey = "automaticSync"
    private let service = CBUUID(string: "0000A51A-12BB-C111-1337-00099AACDEF0")
    private let dataID = CBUUID(string: "0000A51A-12BB-C111-1337-00099AACDEF1")
    private let confirmID = CBUUID(string: "0000A51A-12BB-C111-1337-00099AACDEF2")
    private let timeID = CBUUID(string: "0000A51A-12BB-C111-1337-00099AACDEF4")

    private(set) var automatic = UserDefaults.standard.bool(forKey: automaticKey)
    private(set) var selected = UserDefaults.standard.string(forKey: deviceKey).flatMap(UUID.init(uuidString:))
    private(set) var candidates: [CBPeripheral] = []
    private(set) var status = "Ready to sync"
    private(set) var busy = false
    var receive: ((Session) -> Bool)?

    @ObservationIgnored private var central: CBCentralManager!
    private var device: CBPeripheral?
    private var manual = false
    private(set) var enabling = false
    private var refreshOnDisconnect = false
    private var retryAfterFailure = false
    private var timeout: Task<Void, Never>?
    private var retry: Task<Void, Never>?
    private var wantsConnection: Bool { automatic || manual }

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main, options: [
            CBCentralManagerOptionRestoreIdentifierKey: "TreadSpan.sessionCentral"
        ])
    }

    func start(automatically: Bool) {
        guard !busy else { return }
        enabling = automatically && selected == nil
        if automatically && selected != nil { setAutomatic(true) }
        manual = true
        candidates.removeAll()
        retry?.cancel()
        if let device, device.state == .connected || device.state == .disconnecting {
            // Manual refresh also works with firmware that only sends once per connection.
            refreshOnDisconnect = true
            busy = true
            if device.state == .connected { central.cancelPeripheralConnection(device) }
        } else {
            connectOrScan()
        }
    }

    func select(_ peripheral: CBPeripheral) {
        guard candidates.contains(where: { $0 === peripheral }) else { return }
        selected = peripheral.identifier
        UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: Self.deviceKey)
        if enabling { setAutomatic(true) }
        enabling = false
        candidates.removeAll()
        manual = true
        connectOrScan()
    }

    func stop(forget: Bool = false) {
        setAutomatic(false)
        manual = false
        enabling = false
        refreshOnDisconnect = false
        retryAfterFailure = false
        timeout?.cancel()
        retry?.cancel()
        central.stopScan()
        candidates.removeAll()
        if let device { central.cancelPeripheralConnection(device) }
        device = nil
        if forget {
            selected = nil
            UserDefaults.standard.removeObject(forKey: Self.deviceKey)
        }
        busy = false
        status = "Ready to sync"
    }

    private func setAutomatic(_ enabled: Bool) {
        automatic = enabled
        UserDefaults.standard.set(enabled, forKey: Self.automaticKey)
    }

    private func connectOrScan() {
        guard wantsConnection, central.state == .poweredOn else { return }
        timeout?.cancel()
        if let selected, let known = central.retrievePeripherals(withIdentifiers: [selected]).first {
            connect(known)
        } else {
            busy = !automatic
            status = "Looking for TreadSpan…"
            central.scanForPeripherals(withServices: [service])
        }
        if !automatic {
            timeout = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                guard let self else { return }
                central.stopScan()
                if let device { central.cancelPeripheralConnection(device) }
                device = nil
                manual = false
                busy = false
                if candidates.isEmpty { enabling = false }
                status = candidates.isEmpty ? "Device unavailable. Try again." : "Choose your TreadSpan"
            }
        }
    }

    private func connect(_ peripheral: CBPeripheral) {
        central.stopScan()
        device = peripheral
        peripheral.delegate = self
        status = "Waiting for your TreadSpan"
        busy = !automatic
        switch peripheral.state {
        case .connected: discover(peripheral)
        case .disconnected: central.connect(peripheral)
        case .connecting, .disconnecting: break
        @unknown default: break
        }
    }

    private func discover(_ peripheral: CBPeripheral) {
        busy = true
        status = "Connected · Checking sessions…"
        peripheral.discoverServices([service])
    }

    private func fail(_ message: String) {
        status = message
        busy = false
        timeout?.cancel()
        manual = false
        retryAfterFailure = true
        if let device { central.cancelPeripheralConnection(device) }
    }

    private func lost(_ peripheral: CBPeripheral, failed: Bool) {
        guard device === peripheral else { return }
        device = nil
        timeout?.cancel()
        busy = false
        if refreshOnDisconnect {
            refreshOnDisconnect = false
            connectOrScan()
            return
        }
        if manual { status = "Disconnected. Please retry." }
        manual = false
        guard automatic, central.state == .poweredOn else { return }
        if failed || retryAfterFailure {
            retryAfterFailure = false
            if failed { status = "Connection failed. Retrying…" }
            retry?.cancel()
            retry = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                guard let self, device == nil, automatic else { return }
                connectOrScan()
            }
        } else {
            // A pending Core Bluetooth connection survives suspension and range loss.
            connectOrScan()
        }
    }

    private func characteristic(_ id: CBUUID, on peripheral: CBPeripheral) -> CBCharacteristic? {
        peripheral.services?.first { $0.uuid == service }?.characteristics?.first { $0.uuid == id }
    }
}

// The central and all peripheral callbacks use the main queue.
extension BluetoothManager: @preconcurrency CBCentralManagerDelegate {
    func centralManager(_ central: CBCentralManager, willRestoreState state: [String: Any]) {
        let restored = state[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        for peripheral in restored {
            if automatic && peripheral.identifier == selected {
                device = peripheral
                peripheral.delegate = self
            } else {
                central.cancelPeripheralConnection(peripheral)
            }
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else {
            timeout?.cancel()
            retry?.cancel()
            device = nil
            busy = false
            refreshOnDisconnect = false
            retryAfterFailure = false
            switch central.state {
            case .unauthorized: status = "Allow Bluetooth access in Settings."
            case .unsupported: status = "Bluetooth is unavailable on this device."
            case .poweredOff: status = "Turn on Bluetooth to sync."
            default: status = "Waiting for Bluetooth"
            }
            return
        }
        guard wantsConnection else {
            if central.isScanning { central.stopScan() }
            status = "Ready to sync"
            return
        }
        if let device, device.state == .connected,
           characteristic(dataID, on: device)?.isNotifying == true,
           characteristic(confirmID, on: device) != nil {
            status = "Connected · Listening for walks"
        } else {
            connectOrScan()
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard wantsConnection, device == nil else { return }
        if let selected {
            if peripheral.identifier == selected { connect(peripheral) }
        } else if !candidates.contains(where: { $0.identifier == peripheral.identifier }) {
            candidates.append(peripheral)
            status = "Choose your TreadSpan"
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard device === peripheral, wantsConnection else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        discover(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        lost(peripheral, failed: true)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        lost(peripheral, failed: false)
    }
}

extension BluetoothManager: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === device else { return }
        guard error == nil, let found = peripheral.services?.first(where: { $0.uuid == service }) else {
            return fail("TreadSpan service unavailable.")
        }
        peripheral.discoverCharacteristics([dataID, confirmID, timeID], for: found)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral === device else { return }
        guard error == nil, let data = characteristic(dataID, on: peripheral),
              characteristic(confirmID, on: peripheral) != nil else {
            return fail("Missing TreadSpan session characteristics.")
        }
        // Keep the logger clock in sync without making session delivery depend on a time read.
        if let clock = characteristic(timeID, on: peripheral) {
            let epoch = UInt32(Date.now.timeIntervalSince1970).bigEndian
            peripheral.writeValue(withUnsafeBytes(of: epoch) { Data($0) }, for: clock, type: .withResponse)
        }
        if !data.isNotifying {
            peripheral.setNotifyValue(true, for: data)
        } else {
            busy = false
            status = "Connected · Listening for walks"
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard peripheral === device, characteristic.uuid == dataID else { return }
        if error != nil || !characteristic.isNotifying { fail("Couldn’t subscribe to sessions.") }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === device, peripheral.identifier == selected, characteristic.uuid == dataID else { return }
        guard error == nil, let packet = characteristic.value else { return fail("Session transfer failed.") }
        if packet == Data([0xff]) {
            timeout?.cancel()
            manual = false
            busy = false
            status = automatic ? "Connected · Listening for walks" : "Session check complete"
            if !automatic { central.cancelPeripheralConnection(peripheral) }
            return
        }

        guard let session = Session(packet: packet, device: peripheral.identifier),
              let confirm = self.characteristic(confirmID, on: peripheral) else {
            return fail("Invalid session. Check the logger clock and reconnect.")
        }
        guard receive?(session) == true else { return fail("Transfer interrupted. Session retained.") }
        busy = true
        status = "Receiving sessions…"
        peripheral.writeValue(Data([0x01]), for: confirm, type: .withResponse)
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === device, characteristic.uuid == confirmID, error != nil else { return }
        fail("Acknowledgement failed. Session retained for retry.")
    }
}
