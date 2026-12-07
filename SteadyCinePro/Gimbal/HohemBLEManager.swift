import Foundation
import CoreBluetooth
import Combine

struct DiscoveredBLEDevice: Identifiable, Equatable {
    let id: UUID
    let name: String
    let rssi: Int
    let isLikelyHohem: Bool
}

struct DiscoveredGATTService: Identifiable {
    let id: String
    let uuid: CBUUID
    var characteristics: [DiscoveredGATTCharacteristic]
}

struct DiscoveredGATTCharacteristic: Identifiable {
    let id: String
    let uuid: CBUUID
    let characteristic: CBCharacteristic
    var canWrite: Bool {
        characteristic.properties.contains(.write) || characteristic.properties.contains(.writeWithoutResponse)
    }
    var canNotify: Bool {
        characteristic.properties.contains(.notify) || characteristic.properties.contains(.indicate)
    }
}

struct BLEPacketLogEntry: Identifiable {
    let id = UUID()
    let timestamp: Date
    let direction: String // "TX" | "RX" | "SYS"
    let detail: String
}

/// Live telemetry parsed from gimbal notifications.
struct GimbalTelemetry: Equatable {
    var batteryPercent: Int? = nil
    var panAngleDegrees: Double? = nil
    var tiltAngleDegrees: Double? = nil
    var rollAngleDegrees: Double? = nil
    var isCharging: Bool? = nil
    var firmwareVersion: String? = nil
}

@MainActor
final class HohemBLEManager: NSObject, ObservableObject {
    @Published var connectionState: GimbalConnectionState = .disconnected
    @Published var bluetoothPoweredOn: Bool = false
    @Published var discoveredDevices: [DiscoveredBLEDevice] = []
    @Published var discoveredServices: [DiscoveredGATTService] = []
    @Published var packetLogs: [BLEPacketLogEntry] = []

    @Published var currentMode: HohemGimbalMode = .pf
    @Published var tuning = GimbalTuningSettings() {
        didSet { pushTuningToGimbal() }
    }
    @Published var telemetry = GimbalTelemetry()
    @Published var gimbalBatteryPercent: Int? = nil
    @Published var virtualPan: Double = 0
    @Published var virtualTilt: Double = 0
    @Published var virtualRoll: Double = 0
    @Published var calibrationStep: Int = 0 // 0 = idle, 1..6 = sides
    @Published var lastCommandSent: String = "—"

    let commandStore: GimbalCommandStore

    private var centralManager: CBCentralManager?
    private var peripheralsById: [UUID: CBPeripheral] = [:]
    private var connectedPeripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?
    private var notifyCharacteristic: CBCharacteristic?
    private var lastJoystickSendTime: Date = .distantPast
    private var lastTuningPushTime: Date = .distantPast
    private var pendingTuningPush: Task<Void, Never>?

    init(commandStore: GimbalCommandStore = GimbalCommandStore()) {
        self.commandStore = commandStore
        super.init()
        self.centralManager = CBCentralManager(delegate: self, queue: .main)
    }

    deinit {
        pendingTuningPush?.cancel()
        if let p = connectedPeripheral {
            centralManager?.cancelPeripheralConnection(p)
        }
    }

    // MARK: - Scanning & Connection
    func startScan() {
        guard bluetoothPoweredOn else {
            log("SYS", "Bluetooth is powered off or unauthorized.")
            return
        }
        discoveredDevices.removeAll()
        connectionState = .scanning
        centralManager?.scanForPeripherals(withServices: nil, options: [
            CBCentralManagerScanOptionAllowDuplicatesKey: false
        ])
        log("SYS", "Scanning for Hohem iSteady X3 SE (SX3-*)...")
    }

    func stopScan() {
        centralManager?.stopScan()
        if case .scanning = connectionState {
            connectionState = .disconnected
        }
    }

    func connect(to device: DiscoveredBLEDevice) {
        guard let peripheral = peripheralsById[device.id] else { return }
        stopScan()
        connectionState = .connecting(device.name)
        peripheral.delegate = self
        centralManager?.connect(peripheral, options: nil)
        log("SYS", "Connecting to \(device.name)...")
    }

    func enableSimulatedMode() {
        stopScan()
        if let p = connectedPeripheral {
            centralManager?.cancelPeripheralConnection(p)
        }
        connectedPeripheral = nil
        connectionState = .simulated
        gimbalBatteryPercent = 92
        telemetry.batteryPercent = 92
        log("SYS", "Simulated Hohem iSteady X3 SE active.")
    }

    func disconnect() {
        if let p = connectedPeripheral {
            centralManager?.cancelPeripheralConnection(p)
        }
        connectedPeripheral = nil
        writeCharacteristic = nil
        notifyCharacteristic = nil
        discoveredServices.removeAll()
        connectionState = .disconnected
        gimbalBatteryPercent = nil
        telemetry = GimbalTelemetry()
    }

    // MARK: - Gimbal Commands
    func setMode(_ mode: HohemGimbalMode) {
        currentMode = mode
        let key: GimbalCommandKey
        switch mode {
        case .pf: key = .modePF
        case .ptf: key = .modePTF
        case .lock: key = .modeLock
        case .pov: key = .modePOV
        case .inception: key = .modeInception
        }
        sendMappedCommand(key)
    }

    func recenter() {
        virtualPan = 0
        virtualTilt = 0
        virtualRoll = 0
        sendMappedCommand(.recenter)
    }

    func toggleOrientation() {
        tuning.startupOrientation = tuning.startupOrientation == .landscape ? .portrait : .landscape
        sendMappedCommand(.switchOrientation)
    }

    func toggleFillLight() {
        tuning.fillLightEnabled.toggle()
        if tuning.fillLightEnabled {
            sendParameterizedCommand(.fillLightBrightness, parameter: tuning.fillLightBrightness)
        } else {
            sendParameterizedCommand(.fillLightBrightness, parameter: 0)
        }
    }

    func setFillLightBrightness(_ value: Double) {
        tuning.fillLightBrightness = max(0, min(1, value))
        if tuning.fillLightEnabled {
            sendParameterizedCommand(.fillLightBrightness, parameter: tuning.fillLightBrightness)
        }
    }

    func startSixSideCalibration() {
        calibrationStep = 1
        sendMappedCommand(.calibrate6Axis)
    }

    func advanceCalibrationStep() {
        if calibrationStep < 6 {
            calibrationStep += 1
        } else {
            calibrationStep = 0
            log("SYS", "6-side calibration sequence completed.")
        }
    }

    func requestBattery() {
        sendMappedCommand(.requestBattery)
    }

    func requestAttitude() {
        sendMappedCommand(.requestAttitude)
    }

    func sleep() {
        sendMappedCommand(.sleep)
    }

    func wake() {
        sendMappedCommand(.wake)
    }

    func sendJoystick(pan: Double, tilt: Double, roll: Double = 0) {
        let p = abs(pan) < tuning.deadzone ? 0 : (tuning.invertPan ? -pan : pan) * tuning.panSpeed
        let t = abs(tilt) < tuning.deadzone ? 0 : (tuning.invertTilt ? -tilt : tilt) * tuning.tiltSpeed
        let r = abs(roll) < tuning.deadzone ? 0 : (tuning.invertRoll ? -roll : roll) * tuning.rollSpeed
        virtualPan = max(-1, min(1, p))
        virtualTilt = max(-1, min(1, t))
        virtualRoll = max(-1, min(1, r))

        let now = Date()
        guard now.timeIntervalSince(lastJoystickSendTime) >= 0.05 else { return }
        lastJoystickSendTime = now

        if p == 0 && t == 0 && r == 0 {
            sendMappedCommand(.stopMotors)
            return
        }

        // Send the dominant axis command (directional). In a real protocol this would
        // be a single proportional packet; here we map to the closest directional key.
        let absP = abs(p), absT = abs(t), absR = abs(r)
        if absP >= absT && absP >= absR {
            sendMappedCommand(p > 0 ? .panRight : .panLeft)
        } else if absT >= absR {
            sendMappedCommand(t > 0 ? .tiltUp : .tiltDown)
        } else {
            sendMappedCommand(r > 0 ? .rollRight : .rollLeft)
        }
    }

    // MARK: - Tuning → Gimbal push
    /// Sends the current tuning values to the gimbal.
    /// Uses throttling + debounce to avoid BLE flooding while ensuring the final value is always sent.
    private func pushTuningToGimbal() {
        let now = Date()
        // Immediate push if enough time has passed
        if now.timeIntervalSince(lastTuningPushTime) >= 0.15 {
            lastTuningPushTime = now
            sendTuningCommands()
            return
        }
        // Otherwise, debounce: cancel pending and schedule a final push
        pendingTuningPush?.cancel()
        pendingTuningPush = Task {
            try? await Task.sleep(nanoseconds: 120_000_000) // 120ms
            if Task.isCancelled { return }
            await MainActor.run {
                self.lastTuningPushTime = Date()
                self.sendTuningCommands()
            }
        }
    }

    private func sendTuningCommands() {
        sendParameterizedCommand(.setPanSpeed, parameter: tuning.panSpeed)
        sendParameterizedCommand(.setTiltSpeed, parameter: tuning.tiltSpeed)
        sendParameterizedCommand(.setRollSpeed, parameter: tuning.rollSpeed)
        sendParameterizedCommand(.setMotorStrength, parameter: tuning.motorStrength)
        sendParameterizedCommand(.setFollowSpeed, parameter: tuning.followSpeed)
    }

    /// Push every tuning setting immediately (used after connecting).
    func pushAllSettings() {
        lastTuningPushTime = .distantPast
        pushTuningToGimbal()
        if tuning.fillLightEnabled {
            sendParameterizedCommand(.fillLightBrightness, parameter: tuning.fillLightBrightness)
        }
        setMode(currentMode)
    }

    // MARK: - Raw Command Dispatch
    func sendMappedCommand(_ key: GimbalCommandKey) {
        guard let data = commandStore.profile.data(for: key) else {
            log("SYS", "No hex defined for command: \(key.rawValue)")
            return
        }
        sendRawData(data, label: key.rawValue)
    }

    func sendParameterizedCommand(_ key: GimbalCommandKey, parameter: Double) {
        guard let data = commandStore.profile.data(for: key, parameter: parameter) else {
            log("SYS", "No hex template for parameterized command: \(key.rawValue)")
            return
        }
        sendRawData(data, label: "\(key.rawValue)(\(Int(parameter * 100))%)")
    }

    func sendRawHex(_ hexString: String) {
        guard let data = Data.fromHexString(hexString) else {
            log("SYS", "Invalid hex string: \(hexString)")
            return
        }
        sendRawData(data, label: "manual")
    }

    func selectWriteCharacteristic(_ characteristic: CBCharacteristic) {
        writeCharacteristic = characteristic
        commandStore.profile.writeCharacteristicUUID = characteristic.uuid.uuidString
        log("SYS", "Bound write characteristic: \(characteristic.uuid.uuidString)")
    }

    func selectNotifyCharacteristic(_ characteristic: CBCharacteristic) {
        notifyCharacteristic = characteristic
        commandStore.profile.notifyCharacteristicUUID = characteristic.uuid.uuidString
        if let p = connectedPeripheral {
            p.setNotifyValue(true, for: characteristic)
        }
        log("SYS", "Bound notify characteristic: \(characteristic.uuid.uuidString)")
    }

    private func sendRawData(_ data: Data, label: String) {
        lastCommandSent = label
        if case .simulated = connectionState {
            log("TX(SIM)", "[\(label)] \(data.toHexString())")
            // Simulate telemetry response for battery request
            if label.contains("battery") {
                Task { @MainActor in
                    self.gimbalBatteryPercent = 92
                    self.telemetry.batteryPercent = 92
                }
            }
            return
        }
        guard let peripheral = connectedPeripheral,
              let char = writeCharacteristic else {
            log("SYS", "Not sent [\(label)] — no active BLE write characteristic.")
            return
        }
        let type: CBCharacteristicWriteType = char.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        peripheral.writeValue(data, for: char, type: type)
        log("TX", "[\(label)] \(data.toHexString())")
    }

    private func log(_ direction: String, _ detail: String) {
        packetLogs.insert(BLEPacketLogEntry(timestamp: Date(), direction: direction, detail: detail), at: 0)
        if packetLogs.count > 200 {
            packetLogs.removeLast(packetLogs.count - 200)
        }
    }

    // MARK: - Telemetry Parsing
    private func parseTelemetry(_ data: Data) {
        let bytes = [UInt8](data)
        guard bytes.count >= 3 else { return }

        // Heuristic parser for common Hohem-style notification frames.
        // Frame format guess: AA [cmd] [len] [payload...] [checksum]
        // Battery: cmd 0x07 → payload byte = percent
        // Attitude: cmd 0x09 → 3x int16 (pan, tilt, roll) in 0.1° units
        switch bytes[1] {
        case 0x07 where bytes.count >= 4:
            let percent = Int(bytes[3])
            telemetry.batteryPercent = percent
            gimbalBatteryPercent = percent
        case 0x09 where bytes.count >= 9:
            let pan = Int16(bytes[3]) << 8 | Int16(bytes[4])
            let tilt = Int16(bytes[5]) << 8 | Int16(bytes[6])
            let roll = Int16(bytes[7]) << 8 | Int16(bytes[8])
            telemetry.panAngleDegrees = Double(pan) / 10.0
            telemetry.tiltAngleDegrees = Double(tilt) / 10.0
            telemetry.rollAngleDegrees = Double(roll) / 10.0
        default:
            break
        }
    }
}

// MARK: - CBCentralManagerDelegate & CBPeripheralDelegate
extension HohemBLEManager: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        Task { @MainActor in
            self.bluetoothPoweredOn = (state == .poweredOn)
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let name = peripheral.name
            ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
            ?? "Unknown BLE"
        let upper = name.uppercased()
        let isHohem = upper.contains("SX3") || upper.contains("HOHEM") || upper.contains("ISTEADY") || upper.contains("X3")
        let id = peripheral.identifier
        let rssiVal = RSSI.intValue

        Task { @MainActor in
            self.peripheralsById[id] = peripheral
            let item = DiscoveredBLEDevice(id: id, name: name, rssi: rssiVal, isLikelyHohem: isHohem)
            if let idx = self.discoveredDevices.firstIndex(where: { $0.id == id }) {
                self.discoveredDevices[idx] = item
            } else {
                self.discoveredDevices.append(item)
            }
            self.discoveredDevices.sort {
                if $0.isLikelyHohem != $1.isLikelyHohem { return $0.isLikelyHohem }
                return $0.rssi > $1.rssi
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        let name = peripheral.name ?? "Hohem Gimbal"
        Task { @MainActor in
            self.connectedPeripheral = peripheral
            self.connectionState = .connected(name: name, rssi: -55)
            self.discoveredServices.removeAll()
            self.log("SYS", "Connected to \(name). Discovering GATT services...")
            peripheral.discoverServices(nil)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            self.connectedPeripheral = nil
            self.writeCharacteristic = nil
            self.notifyCharacteristic = nil
            self.connectionState = .disconnected
            self.log("SYS", "Disconnected: \(error?.localizedDescription ?? "clean")")
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = peripheral.services else { return }
        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let chars = service.characteristics else { return }
        let serviceUUID = service.uuid

        Task { @MainActor in
            let wrappedChars = chars.map {
                DiscoveredGATTCharacteristic(id: $0.uuid.uuidString, uuid: $0.uuid, characteristic: $0)
            }
            let svcModel = DiscoveredGATTService(
                id: serviceUUID.uuidString,
                uuid: serviceUUID,
                characteristics: wrappedChars
            )
            if let idx = self.discoveredServices.firstIndex(where: { $0.id == svcModel.id }) {
                self.discoveredServices[idx] = svcModel
            } else {
                self.discoveredServices.append(svcModel)
            }

            let targetWriteUUID = self.commandStore.profile.writeCharacteristicUUID.uppercased()
            let targetNotifyUUID = self.commandStore.profile.notifyCharacteristicUUID.uppercased()

            for c in chars {
                let uuidStr = c.uuid.uuidString.uppercased()
                if c.properties.contains(.notify) || c.properties.contains(.indicate) {
                    if uuidStr == targetNotifyUUID || self.notifyCharacteristic == nil {
                        self.notifyCharacteristic = c
                        peripheral.setNotifyValue(true, for: c)
                        self.log("SYS", "Auto-selected notify char \(uuidStr)")
                    }
                }
                if (c.properties.contains(.write) || c.properties.contains(.writeWithoutResponse)) &&
                    (uuidStr == targetWriteUUID || self.writeCharacteristic == nil) {
                    self.writeCharacteristic = c
                    self.log("SYS", "Auto-selected write char \(uuidStr)")
                }
            }

            // Once write char is bound, push all current settings
            if self.writeCharacteristic != nil {
                self.pushAllSettings()
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }
        let hex = data.toHexString()
        let uuidStr = characteristic.uuid.uuidString
        Task { @MainActor in
            self.log("RX", "[\(uuidStr)] \(hex)")
            self.parseTelemetry(data)
        }
    }
}
