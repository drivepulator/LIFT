import Foundation
import CoreBluetooth

/// Bluetooth heart-rate strap (Heart Rate Service 0x180D), same protocol as FIGHT.
/// Remembers the last strap and reconnects to it automatically.
final class HeartRateMonitor: NSObject, ObservableObject {
    struct Device: Identifiable, Equatable {
        let id: UUID
        let name: String
        let rssi: Int
    }

    enum State: Equatable {
        case off, idle, scanning, connecting, connected
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var bpm: Int = 0
    @Published private(set) var deviceName: String?
    @Published private(set) var found: [Device] = []
    /// Latest beat-to-beat intervals (ms).
    @Published private(set) var rr: [Double] = []
    /// Total RR intervals received (to find the new ones in `rr`).
    private(set) var rrCount = 0

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var lastBeat = Date.distantPast
    private let savedKey = "lift.hr.device"

    private static let hrService = CBUUID(string: "180D")
    private static let hrMeasurement = CBUUID(string: "2A37")

    var isConnected: Bool { state == .connected }
    var hasSavedDevice: Bool { UserDefaults.standard.string(forKey: savedKey) != nil }

    /// Starts Bluetooth. Only call once the user has asked for a strap (triggers the permission prompt).
    func start() {
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main,
                                       options: [CBCentralManagerOptionShowPowerAlertKey: true])
        } else {
            reconnectSaved()
        }
    }

    /// Reconnect quietly at launch if a strap was paired before.
    func resumeIfPaired() {
        if hasSavedDevice { start() }
    }

    func scan() {
        guard let central, central.state == .poweredOn else { start(); return }
        found = []
        state = .scanning
        central.scanForPeripherals(withServices: [Self.hrService], options: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let self, self.state == .scanning else { return }
            self.central?.stopScan()
            self.state = .idle
        }
    }

    func connect(_ device: Device) {
        guard let p = peripherals[device.id], let central else { return }
        central.stopScan()
        state = .connecting
        peripheral = p
        p.delegate = self
        central.connect(p, options: nil)
        UserDefaults.standard.set(device.id.uuidString, forKey: savedKey)
    }

    func forget() {
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        UserDefaults.standard.removeObject(forKey: savedKey)
        peripheral = nil
        deviceName = nil
        bpm = 0
        state = .idle
    }

    /// Current BPM if the reading is fresh (last 5 s).
    var liveBPM: Int? {
        guard isConnected, bpm > 0, Date().timeIntervalSince(lastBeat) < 5 else { return nil }
        return bpm
    }

    /// Screenshot mode: pretend a strap is connected and beating.
    func simulate(bpm: Int, name: String) {
        state = .connected
        deviceName = name
        self.bpm = bpm
        lastBeat = Date()
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { self?.lastBeat = Date() }
        }
    }

    private func reconnectSaved() {
        guard let central, central.state == .poweredOn, peripheral == nil,
              let s = UserDefaults.standard.string(forKey: savedKey), let id = UUID(uuidString: s),
              let p = central.retrievePeripherals(withIdentifiers: [id]).first else { return }
        peripheral = p
        p.delegate = self
        state = .connecting
        central.connect(p, options: nil)
    }

    /// Heart Rate Measurement (0x2A37): flags, 8- or 16-bit BPM, optional energy, RR in 1/1024 s.
    static func parse(_ data: Data) -> (bpm: Int, rr: [Double]) {
        let b = [UInt8](data)
        guard b.count >= 2 else { return (0, []) }
        let flags = b[0]
        var i = 1
        let bpm: Int
        if flags & 0x01 == 0 {
            bpm = Int(b[1]); i = 2
        } else {
            guard b.count >= 3 else { return (0, []) }
            bpm = Int(b[1]) | Int(b[2]) << 8; i = 3
        }
        if flags & 0x08 != 0 { i += 2 }
        var rr: [Double] = []
        if flags & 0x10 != 0 {
            while i + 1 < b.count {
                let v = Int(b[i]) | Int(b[i + 1]) << 8
                rr.append(Double(v) / 1024 * 1000)
                i += 2
            }
        }
        return (bpm, rr)
    }
}

extension HeartRateMonitor: CBCentralManagerDelegate, CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if state == .off { state = .idle }
            reconnectSaved()
        default:
            state = .off
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        peripherals[peripheral.identifier] = peripheral
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? "Heart rate monitor"
        let d = Device(id: peripheral.identifier, name: name, rssi: RSSI.intValue)
        if let idx = found.firstIndex(where: { $0.id == d.id }) { found[idx] = d } else { found.append(d) }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        state = .connected
        deviceName = peripheral.name ?? "Heart rate monitor"
        peripheral.discoverServices([Self.hrService])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard UserDefaults.standard.string(forKey: savedKey) != nil else { state = .idle; return }
        // Straps drop out mid-set when you sweat or turn: reconnect automatically.
        state = .connecting
        central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        state = .idle
        self.peripheral = nil
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for s in peripheral.services ?? [] where s.uuid == Self.hrService {
            peripheral.discoverCharacteristics([Self.hrMeasurement], for: s)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] where c.uuid == Self.hrMeasurement {
            peripheral.setNotifyValue(true, for: c)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }
        let r = Self.parse(data)
        if r.bpm > 0 {
            bpm = r.bpm
            lastBeat = Date()
        }
        if !r.rr.isEmpty {
            rr = Array((rr + r.rr).suffix(300))
            rrCount += r.rr.count
        }
    }
}
