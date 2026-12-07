import SwiftUI

struct ExposureWheelSheet: View {
    @ObservedObject var coordinator: AppCoordinator
    let popupType: HUDPopupType
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(titleText)
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundColor(.yellow)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.gray)
                }
            }

            switch popupType {
            case .exposure:
                Toggle("Auto Exposure", isOn: $coordinator.camera.autoExposure)
                    .onChange(of: coordinator.camera.autoExposure) { _, _ in
                        coordinator.camera.applyExposureSettings()
                    }
                Toggle("180° Shutter Angle Lock", isOn: $coordinator.camera.shutterAngle180Lock)
                    .onChange(of: coordinator.camera.shutterAngle180Lock) { _, locked in
                        if locked {
                            coordinator.camera.shutterSpeedSeconds = 1.0 / Double(coordinator.camera.frameRate.rawValue * 2)
                            coordinator.camera.applyExposureSettings()
                        }
                    }

                HStack {
                    Text("ISO \(Int(coordinator.camera.isoValue))")
                        .font(.caption.monospaced())
                        .frame(width: 72, alignment: .leading)
                    Slider(
                        value: $coordinator.camera.isoValue,
                        in: coordinator.camera.minISO...min(6400, max(coordinator.camera.minISO + 1, coordinator.camera.maxISO))
                    )
                    .onChange(of: coordinator.camera.isoValue) { _, _ in
                        coordinator.camera.autoExposure = false
                        coordinator.camera.applyExposureSettings()
                    }
                }

                if !coordinator.camera.shutterAngle180Lock {
                    HStack {
                        Text("1/\(Int(round(1.0 / max(0.0001, coordinator.camera.shutterSpeedSeconds))))s")
                            .font(.caption.monospaced())
                            .frame(width: 72, alignment: .leading)
                        Slider(
                            value: Binding(
                                get: { 1.0 / max(0.0005, coordinator.camera.shutterSpeedSeconds) },
                                set: {
                                    coordinator.camera.autoExposure = false
                                    coordinator.camera.shutterSpeedSeconds = 1.0 / $0
                                    coordinator.camera.applyExposureSettings()
                                }
                            ),
                            in: 24...1000
                        )
                    }
                }

            case .wb:
                Toggle("Auto White Balance", isOn: $coordinator.camera.autoWhiteBalance)
                    .onChange(of: coordinator.camera.autoWhiteBalance) { _, _ in
                        coordinator.camera.applyWhiteBalanceSettings()
                    }

                HStack {
                    Text("\(Int(coordinator.camera.kelvin))K")
                        .font(.caption.monospaced())
                        .frame(width: 60, alignment: .leading)
                    Slider(value: $coordinator.camera.kelvin, in: 2500...8500)
                        .onChange(of: coordinator.camera.kelvin) { _, _ in
                            coordinator.camera.autoWhiteBalance = false
                            coordinator.camera.applyWhiteBalanceSettings()
                        }
                }

                HStack {
                    Text("Tint \(Int(coordinator.camera.tint))")
                        .font(.caption.monospaced())
                        .frame(width: 60, alignment: .leading)
                    Slider(value: $coordinator.camera.tint, in: -100...100)
                        .onChange(of: coordinator.camera.tint) { _, _ in
                            coordinator.camera.autoWhiteBalance = false
                            coordinator.camera.applyWhiteBalanceSettings()
                        }
                }

            case .lut:
                Toggle("Enable LUT Preview", isOn: $coordinator.monitoringState.lutPreviewEnabled)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(coordinator.monitoring.availableLUTs) { lut in
                            Button {
                                coordinator.monitoringState.selectedLUTName = lut.name
                                coordinator.monitoringState.lutPreviewEnabled = true
                            } label: {
                                Text(lut.name)
                                    .font(.caption.monospaced())
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(coordinator.monitoringState.selectedLUTName == lut.name ? Color.cyan : Color.white.opacity(0.12), in: Capsule())
                                    .foregroundColor(coordinator.monitoringState.selectedLUTName == lut.name ? .black : .white)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Button("Import .cube 3D LUT...") {
                    coordinator.showLUTImporter = true
                }
                .font(.caption.bold())
                .foregroundColor(.cyan)

            case .creative:
                HStack(spacing: 8) {
                    Button("Dolly Zoom") {
                        coordinator.creative.startDollyZoom(camera: coordinator.camera)
                        onClose()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.pink)

                    Button("Inception 360°") {
                        coordinator.creative.startInception360(camera: coordinator.camera, gimbal: coordinator.gimbal)
                        onClose()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.purple)

                    Button("Tracklapse") {
                        coordinator.creative.startTracklapse(camera: coordinator.camera, gimbal: coordinator.gimbal)
                        onClose()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)

                    Button("Panorama") {
                        coordinator.creative.capturePanoramaStep(camera: coordinator.camera, gimbal: coordinator.gimbal)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.teal)
                }

                if coordinator.creative.isExecutingSequence {
                    Button("Stop Active Sequence", role: .destructive) {
                        coordinator.creative.stopSequence()
                    }
                    .font(.caption.bold())
                }

            case .format:
                EmptyView()
            }
        }
        .padding(14)
        .frame(maxWidth: 460)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.15), lineWidth: 1))
    }

    private var titleText: String {
        switch popupType {
        case .exposure: return "EXPOSURE (ISO & SHUTTER)"
        case .wb: return "WHITE BALANCE & TINT"
        case .lut: return "3D LUT MONITORING (.CUBE)"
        case .creative: return "HOHEM CREATIVE MODES"
        case .format: return "FORMAT"
        }
    }
}
