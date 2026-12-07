import SwiftUI

struct BottomControlDock: View {
    @ObservedObject var coordinator: AppCoordinator
    @Binding var selectedPopup: HUDPopupType?

    var body: some View {
        VStack(spacing: 8) {
            // Quick Monitoring & Hohem Tools Strip (Blackmagic + Hohem Joy)
            HStack(spacing: 8) {
                // Monitoring Assist Toggles
                ToggleChip(label: "ZEBRA", isOn: $coordinator.monitoringState.zebraEnabled, activeColor: .orange)
                ToggleChip(label: "PEAK", isOn: $coordinator.monitoringState.focusPeakingEnabled, activeColor: .green)
                ToggleChip(label: "FALSE", isOn: $coordinator.monitoringState.falseColorEnabled, activeColor: .purple)

                Button {
                    selectedPopup = (selectedPopup == .lut) ? nil : .lut
                } label: {
                    Text(coordinator.monitoringState.lutPreviewEnabled ? "LUT ON" : "LUT")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(coordinator.monitoringState.lutPreviewEnabled ? Color.cyan.opacity(0.28) : Color.black.opacity(0.6), in: Capsule())
                        .overlay(Capsule().stroke(coordinator.monitoringState.lutPreviewEnabled ? Color.cyan : Color.white.opacity(0.2), lineWidth: 1))
                }
                .buttonStyle(.plain)

                Spacer()

                // AI Tracking & Gestures (Hohem Joy Upgrade)
                Button {
                    switch coordinator.vision.mode {
                    case .off: coordinator.vision.mode = .face
                    case .face: coordinator.vision.mode = .object
                    case .object: coordinator.vision.clearTracking()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: coordinator.vision.mode == .off ? "person.crop.rectangle" : "viewfinder.circle.fill")
                        Text(coordinator.vision.mode.rawValue)
                    }
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(coordinator.vision.mode == .off ? .white : .yellow)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(coordinator.vision.mode == .off ? Color.black.opacity(0.6) : Color.yellow.opacity(0.22), in: Capsule())
                    .overlay(Capsule().stroke(coordinator.vision.mode == .off ? Color.white.opacity(0.2) : Color.yellow, lineWidth: 1))
                }
                .buttonStyle(.plain)

                ToggleChip(label: "✋", isOn: $coordinator.vision.gestureControlEnabled, activeColor: .mint)

                Button {
                    selectedPopup = (selectedPopup == .creative) ? nil : .creative
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: coordinator.creative.activeMode.systemImage)
                        Text(coordinator.creative.activeMode.rawValue)
                    }
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(coordinator.creative.activeMode == .standard ? .white : .pink)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.65), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.2), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            // Main Transport & Final Cut Camera-style Focus / Servo Zoom Bar
            HStack(spacing: 12) {
                // Media Gallery Button
                Button {
                    coordinator.showMediaBrowser = true
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "film.stack")
                            .font(.title3)
                        Text("\(coordinator.camera.recordedClips.count)")
                            .font(.system(size: 9, design: .monospaced))
                    }
                    .foregroundColor(.white)
                    .frame(width: 48, height: 48)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                }

                // Lens Switcher (0.5x / 1x / Tele / Selfie)
                HStack(spacing: 4) {
                    ForEach(CameraLensOption.allCases) { lens in
                        Button {
                            coordinator.camera.switchLens(lens)
                        } label: {
                            Text(lens.rawValue)
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(coordinator.camera.activeLens == lens ? .black : .white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(coordinator.camera.activeLens == lens ? Color.yellow : Color.clear, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(Color.black.opacity(0.65), in: Capsule())

                // Smooth Servo Zoom + Manual Focus / Rack Focus A-B-C
                VStack(spacing: 4) {
                    HStack(spacing: 6) {
                        Text(String(format: "ZOOM %.1fx", coordinator.camera.zoomFactor))
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundColor(.cyan)
                            .frame(width: 68, alignment: .leading)

                        Slider(
                            value: Binding(
                                get: { Double(coordinator.camera.zoomFactor) },
                                set: { coordinator.camera.setZoom(factor: CGFloat($0)) }
                            ),
                            in: 1.0...Double(max(2.0, coordinator.camera.maxZoomFactor))
                        )
                        .tint(.cyan)

                        Button("1x") { coordinator.camera.setZoom(factor: 1.0, animatedRampRate: 3.0) }
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundColor(.cyan)
                        Button("2x") { coordinator.camera.setZoom(factor: 2.0, animatedRampRate: 2.5) }
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundColor(.cyan)
                    }

                    HStack(spacing: 6) {
                        Button {
                            coordinator.camera.autoFocus.toggle()
                            coordinator.camera.applyFocusSettings()
                        } label: {
                            Text(coordinator.camera.autoFocus ? "AF" : "MF")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundColor(coordinator.camera.autoFocus ? .yellow : .green)
                                .frame(width: 28)
                        }

                        Slider(
                            value: Binding(
                                get: { Double(coordinator.camera.focusPosition) },
                                set: {
                                    coordinator.camera.autoFocus = false
                                    coordinator.camera.focusPosition = Float($0)
                                    coordinator.camera.applyFocusSettings()
                                }
                            ),
                            in: 0.0...1.0
                        )
                        .tint(.green)

                        // Blackmagic 3-Point Rack Focus A / B / C (tap to pull, long-press to save)
                        ForEach(0..<3, id: \.self) { idx in
                            let pt = coordinator.camera.rackPoints[idx]
                            Text(pt.id)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundColor(pt.lensPosition == nil ? .gray : .black)
                                .frame(width: 22, height: 22)
                                .background(pt.lensPosition == nil ? Color.white.opacity(0.12) : Color.green, in: Circle())
                                .onTapGesture {
                                    coordinator.camera.pullRackFocus(to: idx)
                                }
                                .onLongPressGesture {
                                    coordinator.camera.saveRackFocusPoint(index: idx)
                                }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))

                // Recenter Hohem Gimbal Quick Button
                Button {
                    coordinator.gimbal.recenter()
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "scope")
                            .font(.headline)
                        Text("CENTER")
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                    }
                    .foregroundColor(.white)
                    .frame(width: 48, height: 48)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                }

                // Cinema Record Button
                Button {
                    coordinator.camera.toggleRecording()
                } label: {
                    ZStack {
                        Circle()
                            .stroke(Color.white, lineWidth: 3)
                            .frame(width: 60, height: 60)
                        if coordinator.camera.isRecording {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color.red)
                                .frame(width: 26, height: 26)
                        } else {
                            Circle()
                                .fill(Color.red)
                                .frame(width: 48, height: 48)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }
}

struct ToggleChip: View {
    let label: String
    @Binding var isOn: Bool
    let activeColor: Color

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            Text(label)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundColor(isOn ? activeColor : .white.opacity(0.85))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(isOn ? activeColor.opacity(0.24) : Color.black.opacity(0.6), in: Capsule())
                .overlay(Capsule().stroke(isOn ? activeColor : Color.white.opacity(0.2), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
