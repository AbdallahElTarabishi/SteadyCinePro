import SwiftUI

struct TopTelemetryBar: View {
    @ObservedObject var coordinator: AppCoordinator
    @Binding var selectedPopup: HUDPopupType?
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        Group {
            if verticalSizeClass == .compact {
                landscapeBar
            } else {
                portraitBar
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    private var landscapeBar: some View {
        HStack(spacing: 8) {
            gimbalButton
            telemetryStrip
            Spacer(minLength: 4)
            recordingStatus
            AudioMetersMiniView(reading: coordinator.camera.audioReading)
            storageLabel
            multicamButton
            cleanUIButton
        }
    }

    private var portraitBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                gimbalButton
                Spacer(minLength: 4)
                recordingStatus
                cleanUIButton
            }

            HStack(spacing: 7) {
                telemetryStrip
                AudioMetersMiniView(reading: coordinator.camera.audioReading)
                storageLabel
                multicamButton
            }
        }
    }

    private var gimbalButton: some View {
        Button {
            coordinator.showGimbalDrawer = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: coordinator.gimbal.connectionState.isConnectedOrSimulated ? "gyroscope" : "antenna.radiowaves.left.and.right.slash")
                    .foregroundColor(coordinator.gimbal.connectionState.isConnectedOrSimulated ? .green : .orange)
                Text(coordinator.gimbal.currentMode.rawValue)
                    .fontWeight(.bold)
                if let battery = coordinator.gimbal.gimbalBatteryPercent {
                    Text("\(battery)%")
                        .foregroundColor(.secondary)
                }
            }
            .font(.caption.monospaced())
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    private var telemetryStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                TelemetryPill(title: "FPS", value: "\(coordinator.camera.frameRate.rawValue)", active: selectedPopup == .format) {
                    coordinator.showFormatSettings = true
                }
                TelemetryPill(
                    title: "SHTR",
                    value: coordinator.camera.shutterAngle180Lock
                        ? "180°"
                        : "1/\(Int(round(1.0 / max(0.0001, coordinator.camera.shutterSpeedSeconds))))",
                    active: selectedPopup == .exposure
                ) {
                    togglePopup(.exposure)
                }
                TelemetryPill(
                    title: "ISO",
                    value: coordinator.camera.autoExposure ? "AUTO" : "\(Int(coordinator.camera.isoValue))",
                    active: selectedPopup == .exposure
                ) {
                    togglePopup(.exposure)
                }
                TelemetryPill(
                    title: "WB",
                    value: coordinator.camera.autoWhiteBalance ? "AWB" : "\(Int(coordinator.camera.kelvin))K",
                    active: selectedPopup == .wb
                ) {
                    togglePopup(.wb)
                }
                TelemetryPill(title: coordinator.camera.colorSpace.shortLabel, value: coordinator.camera.codec.shortLabel, active: false) {
                    coordinator.showFormatSettings = true
                }
            }
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var recordingStatus: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(coordinator.camera.isRecording ? Color.red : Color.gray.opacity(0.5))
                .frame(width: 8, height: 8)
            Text(formatDuration(coordinator.camera.recordingDuration))
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundColor(coordinator.camera.isRecording ? .red : .white)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.65), in: Capsule())
        .fixedSize()
    }

    private var storageLabel: some View {
        Text(String(format: "%.0fGB", coordinator.camera.freeStorageGB))
            .font(.caption2.monospaced())
            .foregroundColor(.secondary)
            .fixedSize()
    }

    private var multicamButton: some View {
        Button {
            coordinator.showMulticamSheet = true
        } label: {
            Image(systemName: coordinator.multicam.isActive ? "ipad.and.iphone" : "video.badge.waveform")
                .font(.subheadline)
                .foregroundColor(coordinator.multicam.isActive ? .cyan : .white)
                .padding(7)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    private var cleanUIButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                coordinator.cleanUIHideControls.toggle()
            }
        } label: {
            Image(systemName: coordinator.cleanUIHideControls ? "eye.slash" : "eye")
                .font(.subheadline)
                .foregroundColor(.white)
                .padding(7)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    private func togglePopup(_ type: HUDPopupType) {
        withAnimation(.spring(response: 0.25)) {
            selectedPopup = (selectedPopup == type) ? nil : type
        }
    }

    private func formatDuration(_ t: TimeInterval) -> String {
        let total = Int(t)
        let hrs = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        return String(format: "%02d:%02d:%02d", hrs, mins, secs)
    }
}

enum HUDPopupType {
    case exposure
    case wb
    case format
    case lut
    case creative
}

struct TelemetryPill: View {
    let title: String
    let value: String
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Text(title)
                    .font(.system(size: 8, weight: .semibold, design: .monospaced))
                    .foregroundColor(.gray)
                Text(value)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(active ? .yellow : .white)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(active ? Color.yellow.opacity(0.18) : Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(active ? Color.yellow : Color.white.opacity(0.15), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

struct AudioMetersMiniView: View {
    let reading: AudioLevelReading

    var body: some View {
        VStack(spacing: 2) {
            meterBar(level: reading.normalizedLeft)
            meterBar(level: reading.normalizedRight)
        }
        .frame(width: 44)
        .padding(5)
        .background(Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
    }

    private func meterBar(level: Float) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.white.opacity(0.15))
                Rectangle()
                    .fill(level > 0.85 ? Color.red : (level > 0.65 ? Color.yellow : Color.green))
                    .frame(width: max(2, geo.size.width * CGFloat(level)))
            }
        }
        .frame(height: 4)
        .clipShape(Capsule())
    }
}
