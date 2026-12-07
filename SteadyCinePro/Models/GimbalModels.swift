import Foundation

enum HohemGimbalMode: String, CaseIterable, Identifiable, Codable {
    case pf = "PF"       // Pan Follow
    case ptf = "PTF"     // Pan & Tilt Follow
    case lock = "L"      // All Lock
    case pov = "POV"     // All Follow (POV)
    case inception = "360°" // Spin Shot / Inception

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .pf: return "Pan Follow"
        case .ptf: return "Pan & Tilt"
        case .lock: return "All Lock"
        case .pov: return "POV"
        case .inception: return "Inception 360"
        }
    }

    var shortArabicHint: String {
        switch self {
        case .pf: return "تتبع أفقي فقط"
        case .ptf: return "تتبع أفقي ورأسي"
        case .lock: return "قفل جميع المحاور"
        case .pov: return "حركة حرة كاملة"
        case .inception: return "دوران سينمائي 360"
        }
    }
}

enum GimbalStartupOrientation: String, CaseIterable, Identifiable, Codable {
    case landscape = "Landscape"
    case portrait = "Portrait"

    var id: String { rawValue }
}

enum GimbalConnectionState: Equatable {
    case disconnected
    case scanning
    case connecting(String)
    case connected(name: String, rssi: Int)
    case simulated

    var label: String {
        switch self {
        case .disconnected: return "No Gimbal"
        case .scanning: return "Scanning SX3..."
        case .connecting(let name): return "Connecting \(name)..."
        case .connected(let name, _): return name
        case .simulated: return "X3 SE (Sim)"
        }
    }

    var isConnectedOrSimulated: Bool {
        switch self {
        case .connected, .simulated: return true
        default: return false
        }
    }
}

struct GimbalTuningSettings: Codable {
    var panSpeed: Double = 0.65       // 0.1 - 1.0
    var tiltSpeed: Double = 0.55      // 0.1 - 1.0
    var rollSpeed: Double = 0.40      // 0.1 - 1.0
    var deadzone: Double = 0.08       // 0.0 - 0.3
    var smoothness: Double = 0.72     // 0.1 - 1.0
    var motorStrength: Double = 0.75  // 0.1 - 1.0 (stiffness)
    var invertPan: Bool = false
    var invertTilt: Bool = false
    var invertRoll: Bool = false
    var startupOrientation: GimbalStartupOrientation = .landscape
    var autoTrackEnabled: Bool = true
    var followSpeed: Double = 0.6     // 0.1 - 1.0 (how fast axes follow in PF/PTF)
    var fillLightBrightness: Double = 0.5 // 0.0 - 1.0
    var fillLightEnabled: Bool = false
}

enum GimbalCommandKey: String, CaseIterable, Identifiable, Codable {
    case modePF = "mode_pf"
    case modePTF = "mode_ptf"
    case modeLock = "mode_lock"
    case modePOV = "mode_pov"
    case modeInception = "mode_inception"
    case recenter = "recenter"
    case switchOrientation = "switch_orientation"
    case panLeft = "pan_left"
    case panRight = "pan_right"
    case tiltUp = "tilt_up"
    case tiltDown = "tilt_down"
    case rollLeft = "roll_left"
    case rollRight = "roll_right"
    case stopMotors = "stop_motors"
    case calibrate6Axis = "calibrate_6axis"
    case fillLightToggle = "fill_light_toggle"
    case fillLightBrightness = "fill_light_brightness"
    case setPanSpeed = "set_pan_speed"
    case setTiltSpeed = "set_tilt_speed"
    case setRollSpeed = "set_roll_speed"
    case setMotorStrength = "set_motor_strength"
    case setFollowSpeed = "set_follow_speed"
    case requestBattery = "request_battery"
    case requestAttitude = "request_attitude"
    case sleep = "sleep"
    case wake = "wake"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .modePF: return "Mode: Pan Follow (PF)"
        case .modePTF: return "Mode: Pan & Tilt (PTF)"
        case .modeLock: return "Mode: All Lock (L)"
        case .modePOV: return "Mode: POV"
        case .modeInception: return "Mode: Inception 360"
        case .recenter: return "Recenter Gimbal"
        case .switchOrientation: return "Toggle Landscape/Portrait"
        case .panLeft: return "Pan Left"
        case .panRight: return "Pan Right"
        case .tiltUp: return "Tilt Up"
        case .tiltDown: return "Tilt Down"
        case .rollLeft: return "Roll Left"
        case .rollRight: return "Roll Right"
        case .stopMotors: return "Stop Joystick Motion"
        case .calibrate6Axis: return "Start 6-Side Calibration"
        case .fillLightToggle: return "Toggle Magnetic Fill Light"
        case .fillLightBrightness: return "Set Fill Light Brightness"
        case .setPanSpeed: return "Set Pan Speed"
        case .setTiltSpeed: return "Set Tilt Speed"
        case .setRollSpeed: return "Set Roll Speed"
        case .setMotorStrength: return "Set Motor Strength"
        case .setFollowSpeed: return "Set Follow Speed"
        case .requestBattery: return "Request Battery Level"
        case .requestAttitude: return "Request Attitude (Pan/Tilt/Roll)"
        case .sleep: return "Sleep Gimbal"
        case .wake: return "Wake Gimbal"
        }
    }

    /// Whether the command carries a variable payload (e.g. speed, brightness).
    var isParameterized: Bool {
        switch self {
        case .setPanSpeed, .setTiltSpeed, .setRollSpeed,
             .setMotorStrength, .setFollowSpeed, .fillLightBrightness:
            return true
        default:
            return false
        }
    }
}

enum CreativeModeType: String, CaseIterable, Identifiable {
    case standard = "Cinema"
    case dollyZoom = "Dolly Zoom"
    case inception = "Inception 360"
    case tracklapse = "Tracklapse"
    case panorama = "Panorama"
    case moment = "Moments"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .standard: return "video.fill"
        case .dollyZoom: return "camera.aperture"
        case .inception: return "arrow.triangle.2.circlepath"
        case .tracklapse: return "timelapse"
        case .panorama: return "pano"
        case .moment: return "sparkles"
        }
    }
}

struct TracklapseWaypoint: Identifiable, Codable {
    let id: UUID
    var label: String
    var panOffset: Double   // -1.0 ... 1.0
    var tiltOffset: Double  // -1.0 ... 1.0
    var zoomFactor: CGFloat

    init(id: UUID = UUID(), label: String, panOffset: Double, tiltOffset: Double, zoomFactor: CGFloat = 1.0) {
        self.id = id
        self.label = label
        self.panOffset = panOffset
        self.tiltOffset = tiltOffset
        self.zoomFactor = zoomFactor
    }
}

struct MomentTemplate: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let suggestedFPS: FrameRateOption
    let suggestedMode: HohemGimbalMode
    let durationSeconds: Int
    let lutName: String
    let instructions: String
}
