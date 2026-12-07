import Foundation

struct GimbalProtocolProfile: Codable {
    var serviceUUID: String = "FFF0"
    var writeCharacteristicUUID: String = "FFF2"
    var notifyCharacteristicUUID: String = "FFF1"
    var hexCommands: [String: String] = [
        GimbalCommandKey.modePF.rawValue: "AA 01 01 00 AB",
        GimbalCommandKey.modePTF.rawValue: "AA 01 02 00 AC",
        GimbalCommandKey.modeLock.rawValue: "AA 01 03 00 AD",
        GimbalCommandKey.modePOV.rawValue: "AA 01 04 00 AE",
        GimbalCommandKey.modeInception.rawValue: "AA 01 05 00 AF",
        GimbalCommandKey.recenter.rawValue: "AA 02 01 00 AC",
        GimbalCommandKey.switchOrientation.rawValue: "AA 02 02 00 AD",
        GimbalCommandKey.panLeft.rawValue: "AA 03 01 E0 4B",
        GimbalCommandKey.panRight.rawValue: "AA 03 01 20 8B",
        GimbalCommandKey.tiltUp.rawValue: "AA 03 02 20 8C",
        GimbalCommandKey.tiltDown.rawValue: "AA 03 02 E0 4C",
        GimbalCommandKey.rollLeft.rawValue: "AA 03 03 E0 4D",
        GimbalCommandKey.rollRight.rawValue: "AA 03 03 20 8D",
        GimbalCommandKey.stopMotors.rawValue: "AA 03 00 00 A9",
        GimbalCommandKey.calibrate6Axis.rawValue: "AA 04 01 00 AE",
        GimbalCommandKey.fillLightToggle.rawValue: "AA 05 01 00 AF",
        GimbalCommandKey.fillLightBrightness.rawValue: "AA 05 02 PP QQ",
        GimbalCommandKey.setPanSpeed.rawValue: "AA 06 01 PP QQ",
        GimbalCommandKey.setTiltSpeed.rawValue: "AA 06 02 PP QQ",
        GimbalCommandKey.setRollSpeed.rawValue: "AA 06 03 PP QQ",
        GimbalCommandKey.setMotorStrength.rawValue: "AA 06 04 PP QQ",
        GimbalCommandKey.setFollowSpeed.rawValue: "AA 06 05 PP QQ",
        GimbalCommandKey.requestBattery.rawValue: "AA 07 01 00 AD",
        GimbalCommandKey.requestAttitude.rawValue: "AA 07 02 00 AE",
        GimbalCommandKey.sleep.rawValue: "AA 08 01 00 AF",
        GimbalCommandKey.wake.rawValue: "AA 08 02 00 B0"
    ]

    /// Returns the raw (possibly templated) hex for a command key.
    func data(for key: GimbalCommandKey) -> Data? {
        guard let hex = hexCommands[key.rawValue] else { return nil }
        return Data.fromHexString(hex)
    }

    /// Builds a parameterized command by substituting PP/QQ placeholders with the
    /// normalized 0...1 value encoded as two bytes (high + low).
    func data(for key: GimbalCommandKey, parameter: Double) -> Data? {
        guard let template = hexCommands[key.rawValue] else { return nil }
        let clamped = max(0.0, min(1.0, parameter))
        // Map 0...1 → 0...255
        let value = UInt8(clamped * 255.0)
        let hex = template
            .replacingOccurrences(of: "PP", with: String(format: "%02X", value))
            .replacingOccurrences(of: "QQ", with: "00")
        return Data.fromHexString(hex)
    }
}

final class GimbalCommandStore: ObservableObject {
    @Published var profile: GimbalProtocolProfile {
        didSet { save() }
    }

    private let storageKey = "com.steadycine.hohem.protocolProfile.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(GimbalProtocolProfile.self, from: data) {
            self.profile = decoded
        } else {
            self.profile = GimbalProtocolProfile()
        }
    }

    func updateHex(_ hex: String, for key: GimbalCommandKey) {
        profile.hexCommands[key.rawValue] = hex.uppercased()
    }

    func resetDefaults() {
        profile = GimbalProtocolProfile()
    }

    func exportJSON() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(profile),
              let json = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return json
    }

    func importJSON(_ json: String) -> Bool {
        guard let data = json.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(GimbalProtocolProfile.self, from: data) else {
            return false
        }
        profile = decoded
        return true
    }

    private func save() {
        if let data = try? JSONEncoder().encode(profile) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}

extension Data {
    static func fromHexString(_ string: String) -> Data? {
        let cleaned = string
            .replacingOccurrences(of: "0x", with: "")
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()
        guard cleaned.count % 2 == 0, !cleaned.isEmpty else { return nil }
        var data = Data()
        var index = cleaned.startIndex
        while index < cleaned.endIndex {
            let nextIndex = cleaned.index(index, offsetBy: 2)
            let byteStr = cleaned[index..<nextIndex]
            guard let byte = UInt8(byteStr, radix: 16) else { return nil }
            data.append(byte)
            index = nextIndex
        }
        return data
    }

    func toHexString() -> String {
        map { String(format: "%02X", $0) }.joined(separator: " ")
    }
}
