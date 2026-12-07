import Foundation
import AVFoundation
import SwiftUI

enum VideoCodecOption: String, CaseIterable, Identifiable, Codable {
    case hevc = "HEVC (H.265)"
    case h264 = "H.264"
    case proRes422Proxy = "ProRes 422 Proxy"
    case proRes422LT = "ProRes 422 LT"
    case proRes422 = "ProRes 422"
    case proRes422HQ = "ProRes 422 HQ"

    var id: String { rawValue }

    var avCodecType: AVVideoCodecType {
        switch self {
        case .hevc: return .hevc
        case .h264: return .h264
        case .proRes422Proxy: return .proRes422Proxy
        case .proRes422LT: return .proRes422LT
        case .proRes422: return .proRes422
        case .proRes422HQ: return .proRes422HQ
        }
    }

    var shortLabel: String {
        switch self {
        case .hevc: return "HEVC"
        case .h264: return "H.264"
        case .proRes422Proxy: return "PR Proxy"
        case .proRes422LT: return "PR LT"
        case .proRes422: return "ProRes"
        case .proRes422HQ: return "PR HQ"
        }
    }

    var isProRes: Bool {
        switch self {
        case .proRes422Proxy, .proRes422LT, .proRes422, .proRes422HQ:
            return true
        default:
            return false
        }
    }
}

enum ColorSpaceOption: String, CaseIterable, Identifiable, Codable {
    case rec709 = "Rec.709"
    case hlgHDR = "HLG HDR (10-bit)"
    case appleLog = "Apple Log"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .rec709: return "709"
        case .hlgHDR: return "HLG"
        case .appleLog: return "LOG"
        }
    }
}

enum ResolutionOption: String, CaseIterable, Identifiable, Codable {
    case uhd4K = "4K (3840x2160)"
    case fhd1080 = "1080p (1920x1080)"

    var id: String { rawValue }

    var dimensions: CMVideoDimensions {
        switch self {
        case .uhd4K: return CMVideoDimensions(width: 3840, height: 2160)
        case .fhd1080: return CMVideoDimensions(width: 1920, height: 1080)
        }
    }

    var shortLabel: String {
        switch self {
        case .uhd4K: return "4K"
        case .fhd1080: return "1080p"
        }
    }
}

enum FrameRateOption: Int, CaseIterable, Identifiable, Codable {
    case fps24 = 24
    case fps25 = 25
    case fps30 = 30
    case fps48 = 48
    case fps60 = 60
    case fps120 = 120

    var id: Int { rawValue }
    var label: String { "\(rawValue) fps" }
}

enum FrameGuideRatio: String, CaseIterable, Identifiable, Codable {
    case none = "Off"
    case cinemascope = "2.39:1"
    case flatCinema = "1.85:1"
    case standard16x9 = "16:9"
    case vertical9x16 = "9:16"
    case square1x1 = "1:1"

    var id: String { rawValue }

    var aspectRatio: CGFloat? {
        switch self {
        case .none: return nil
        case .cinemascope: return 2.39
        case .flatCinema: return 1.85
        case .standard16x9: return 16.0 / 9.0
        case .vertical9x16: return 9.0 / 16.0
        case .square1x1: return 1.0
        }
    }
}

enum CameraLensOption: String, CaseIterable, Identifiable {
    case ultraWide = "0.5x"
    case wide = "1x"
    case telephoto = "Tele"
    case front = "Selfie"

    var id: String { rawValue }

    var deviceType: AVCaptureDevice.DeviceType {
        switch self {
        case .ultraWide: return .builtInUltraWideCamera
        case .wide: return .builtInWideAngleCamera
        case .telephoto: return .builtInTelephotoCamera
        case .front: return .builtInWideAngleCamera
        }
    }

    var position: AVCaptureDevice.Position {
        self == .front ? .front : .back
    }
}

struct MonitoringToolsState: Codable {
    var zebraEnabled: Bool = false
    var zebraThreshold: Float = 0.88
    var focusPeakingEnabled: Bool = false
    var peakingColorHex: String = "#00FF66"
    var falseColorEnabled: Bool = false
    var histogramEnabled: Bool = true
    var ruleOfThirdsEnabled: Bool = true
    var horizonLevelEnabled: Bool = true
    var frameGuide: FrameGuideRatio = .cinemascope
    var lutPreviewEnabled: Bool = false
    var selectedLUTName: String = "Rec.709 Cinema"
}

struct RackFocusPoint: Identifiable, Codable {
    let id: String // "A", "B", "C"
    var lensPosition: Float?
}

struct RecordedClipItem: Identifiable, Hashable {
    let id: UUID
    let url: URL
    let createdAt: Date
    let durationSeconds: Double
    let fileSizeBytes: Int64
    let codecLabel: String
    let resolutionLabel: String
    let fps: Int

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }

    var formattedDuration: String {
        let total = Int(durationSeconds)
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}
