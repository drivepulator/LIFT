import Foundation
import CoreBluetooth

/// Bluetooth heart-rate strap or watch (Heart Rate Service 0x180D), same protocol as FIGHT.
/// Finds sensors by themselves: ones already connected to the phone, ones advertising heart rate,
/// and ones whose name looks like a sensor (Garmin watches often don't advertise the service).
/// Remembers the last one and reconnects to it automatically.
final class HeartRateMonitor: NSObject, ObservableObject {
    typealias Device = StrapCandidate

    enum State: Equatable {
        case off, idle, scanning, connecting, connected
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var bpm: Int = 0
    @Published private(set) var deviceName: String?
    @Published private(set) var found: [Device] = []
    /// Why the last connection didn't work, in plain words.
    @Published private(set) var problem: String?
    /// Latest beat-to-beat intervals (ms).
    @Published private(set) var rr: [Double] = []
    /// Total RR intervals received (to find the new ones in `rr`).
    private(set) var rrCount = 0

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var lastBeat = Date.distantPast
    private let savedKey = "lift.hr.device"
    private let savedNameKey = "lift.hr.name"
    /// Connect by itself when a safe choice turns up (see `StrapMatch.autoPick`).
    private var autoPick = false
    private var scanStarted = Date.distantPast
    private var wasConnected = false

    private static let hrService = CBUUID(string: "180D")
    private static let hrMeasurement = CBUUID(string: "2A37")

    var isConnected: Bool { state == .connected }
    var hasSavedDevice: Bool { savedID != nil || savedName != nil }
    private var savedID: UUID? { UserDefaults.standard.string(forKey: savedKey).flatMap(UUID.init(uuidString:)) }
    private var savedName: String? { UserDefaults.standard.string(forKey: savedNameKey) }

    /// Starts Bluetooth (the first call shows the permission prompt).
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

    /// Looks for a sensor and connects by itself when there's a safe choice:
    /// the one paired before, or the only heart-rate device around. Used when a workout starts
    /// and when the strap screen opens.
    func autoConnect() {
        guard !Demo.isActive, state != .connected, state != .connecting else { return }
        autoPick = true
        guard let central, central.state == .poweredOn else { start(); return }
        reconnectSaved()
        if state != .connecting { scan() }
    }

    func scan() {
        guard let central, central.state == .poweredOn else { start(); return }
        found = []
        problem = nil
        state = .scanning
        scanStarted = Date()
        // Sensors already connected to the phone (a watch broadcasting, or another app's strap) don't advertise.
        for p in central.retrieveConnectedPeripherals(withServices: [Self.hrService]) {
            add(p, name: p.name, rssi: -40, advertisesHR: true, connected: true)
        }
        central.scanForPeripherals(withServices: nil, options: nil)
        // With one obvious choice and nothing else after a few seconds, take it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.tryAutoPick() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            guard let self, self.state == .scanning else { return }
            self.central?.stopScan()
            self.state = .idle
            self.autoPick = false
        }
    }

    func connect(_ device: Device) {
        guard let p = peripherals[device.id], let central else { return }
        central.stopScan()
        autoPick = false
        problem = nil
        state = .connecting
        peripheral = p
        p.delegate = self
        central.connect(p, options: nil)
        UserDefaults.standard.set(device.id.uuidString, forKey: savedKey)
        UserDefaults.standard.set(device.name, forKey: savedNameKey)
    }

    func forget() {
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        UserDefaults.standard.removeObject(forKey: savedKey)
        UserDefaults.standard.removeObject(forKey: savedNameKey)
        peripheral = nil
        deviceName = nil
        bpm = 0
        wasConnected = false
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
        guard let central, central.state == .poweredOn, peripheral == nil, let id = savedID,
              let p = central.retrievePeripherals(withIdentifiers: [id]).first else { return }
        peripheral = p
        p.delegate = self
        state = .connecting
        central.connect(p, options: nil)
    }

    private func add(_ p: CBPeripheral, name: String?, rssi: Int, advertisesHR: Bool, connected: Bool = false) {
        peripherals[p.identifier] = p
        let raw = (name?.isEmpty == false) ? name : nil
        if let i = found.firstIndex(where: { $0.id == p.identifier }) {
            var d = found[i]
            d.advertisesHR = d.advertisesHR || advertisesHR
            d.alreadyConnected = d.alreadyConnected || connected
            if let raw { d.name = raw }
            guard abs(d.rssi - rssi) >= 4 || d != found[i] else { return }
            d.rssi = rssi
            found[i] = d
        } else {
            // Anonymous devices that don't say they measure heart rate are noise.
            guard raw != nil || advertisesHR else { return }
            found.append(Device(id: p.identifier, name: raw ?? "Heart rate sensor", rssi: rssi,
                                advertisesHR: advertisesHR, alreadyConnected: connected))
        }
        found = StrapMatch.sorted(found)
        // The device paired before shows up: connect at once.
        if autoPick, hasSavedDevice { tryAutoPick() }
    }

    private func tryAutoPick() {
        guard autoPick, state == .scanning,
              let id = StrapMatch.autoPick(found, savedID: savedID, savedName: savedName),
              let d = found.first(where: { $0.id == id }) else { return }
        connect(d)
    }

    @MainActor private static func play(_ e: Feedback.Event) { Feedback.play(e) }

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
            if autoPick, state != .connecting { scan() }
        default:
            state = .off
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
        add(peripheral, name: name, rssi: RSSI.intValue, advertisesHR: services.contains(Self.hrService))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        // Connected, but heart rate only counts once the service turns up (some devices don't have it).
        deviceName = peripheral.name ?? savedName ?? "Heart rate sensor"
        peripheral.discoverServices([Self.hrService])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let had = wasConnected
        wasConnected = false
        guard hasSavedDevice, peripheral.identifier == self.peripheral?.identifier else { state = .idle; return }
        if had { Task { @MainActor in Self.play(.disconnected) } }
        // Straps drop out mid-set when you sweat or turn: reconnect automatically.
        state = .connecting
        central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        state = .idle
        problem = "Couldn't connect. Wake the sensor (put it on, wet the strap) and try again."
        self.peripheral = nil
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let hr = (peripheral.services ?? []).filter { $0.uuid == Self.hrService }
        guard !hr.isEmpty else {
            // Not a heart-rate sensor (or a watch that isn't broadcasting): let it go and say how to fix it.
            central?.cancelPeripheralConnection(peripheral)
            UserDefaults.standard.removeObject(forKey: savedKey)
            UserDefaults.standard.removeObject(forKey: savedNameKey)
            self.peripheral = nil
            deviceName = nil
            state = .idle
            problem = "\(peripheral.name ?? "That device") isn't sending heart rate. On a Garmin watch, turn on Broadcast Heart Rate first."
            Task { @MainActor in Self.play(.warning) }
            return
        }
        state = .connected
        if !wasConnected { Task { @MainActor in Self.play(.connected) } }
        wasConnected = true
        if let n = peripheral.name { UserDefaults.standard.set(n, forKey: savedNameKey) }
        for s in hr { peripheral.discoverCharacteristics([Self.hrMeasurement], for: s) }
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
