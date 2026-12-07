import SwiftUI

struct GimbalControlDrawer: View {
    @ObservedObject var coordinator: AppCoordinator
    @Environment(\.dismiss) private var dismiss
    @State private var showGATTInspector = false
    @State private var joystickOffset: CGSize = .zero

    var body: some View {
        NavigationStack {
            List {
                // 1. Connection Section (SX3-XXXXXX BLE + Simulator)
                Section("Hohem iSteady X3 SE Connection") {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(coordinator.gimbal.connectionState.label)
                                .font(.headline)
                            Text("Bluetooth LE • Handle & Magnetic Remote")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        if coordinator.gimbal.connectionState.isConnectedOrSimulated {
                            Button("Disconnect", role: .destructive) {
                                coordinator.gimbal.disconnect()
                            }
                        } else {
                            Button("Scan SX3") {
                                coordinator.gimbal.startScan()
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }

                    if !coordinator.gimbal.discoveredDevices.isEmpty {
                        ForEach(coordinator.gimbal.discoveredDevices.prefix(6)) { dev in
                            Button {
                                coordinator.gimbal.connect(to: dev)
                            } label: {
                                HStack {
                                    Image(systemName: dev.isLikelyHohem ? "star.fill" : "dot.radiowaves.left.and.right")
                                        .foregroundColor(dev.isLikelyHohem ? .yellow : .gray)
                                    Text(dev.name)
                                        .foregroundColor(.primary)
                                    Spacer()
                                    Text("\(dev.rssi) dBm")
                                        .font(.caption.monospaced())
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }

                    Button("Enable Simulated X3 SE Mode (Test Without Hardware)") {
                        coordinator.gimbal.enableSimulatedMode()
                    }
                    .font(.subheadline)
                    .foregroundColor(.cyan)
                }

                // 2. Gimbal Modes & Virtual Joystick
                Section("Stabilizer Modes & Virtual Joystick") {
                    Picker("Gimbal Mode", selection: Binding(
                        get: { coordinator.gimbal.currentMode },
                        set: { coordinator.gimbal.setMode($0) }
                    )) {
                        ForEach(HohemGimbalMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text("\(coordinator.gimbal.currentMode.displayName) — \(coordinator.gimbal.currentMode.shortArabicHint)")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    HStack(spacing: 16) {
                        // Interactive Virtual Joystick
                        ZStack {
                            Circle()
                                .stroke(Color.gray.opacity(0.4), lineWidth: 2)
                                .background(Circle().fill(Color.black.opacity(0.25)))
                                .frame(width: 110, height: 110)

                            Circle()
                                .fill(Color.yellow)
                                .frame(width: 34, height: 34)
                                .offset(joystickOffset)
                                .gesture(
                                    DragGesture()
                                        .onChanged { value in
                                            let radius: CGFloat = 38
                                            let dx = max(-radius, min(radius, value.translation.width))
                                            let dy = max(-radius, min(radius, value.translation.height))
                                            joystickOffset = CGSize(width: dx, height: dy)
                                            coordinator.gimbal.sendJoystick(
                                                pan: Double(dx / radius),
                                                tilt: Double(-dy / radius)
                                            )
                                        }
                                        .onEnded { _ in
                                            withAnimation(.spring()) {
                                                joystickOffset = .zero
                                            }
                                            coordinator.gimbal.sendJoystick(pan: 0, tilt: 0)
                                        }
                                )
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Button("Recenter (Double-Trigger)") {
                                coordinator.gimbal.recenter()
                            }
                            .buttonStyle(.bordered)

                            Button("Flip Landscape / Portrait") {
                                coordinator.gimbal.toggleOrientation()
                            }
                            .buttonStyle(.bordered)

                            Button("Toggle Fill Light") {
                                coordinator.gimbal.toggleFillLight()
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(.vertical, 6)
                }

                // 3. Hohem Joy Hardware Tuning & 6-Side Calibration
                Section("Motor Tuning & Calibration") {
                    Toggle("AI Auto-Track Gimbal Output", isOn: $coordinator.gimbal.tuning.autoTrackEnabled)

                    Picker("Startup Orientation", selection: $coordinator.gimbal.tuning.startupOrientation) {
                        ForEach(GimbalStartupOrientation.allCases) { o in
                            Text(o.rawValue).tag(o)
                        }
                    }

                    VStack(alignment: .leading) {
                        Text("Pan Speed: \(Int(coordinator.gimbal.tuning.panSpeed * 100))%")
                            .font(.caption)
                        Slider(value: $coordinator.gimbal.tuning.panSpeed, in: 0.1...1.0)
                    }

                    VStack(alignment: .leading) {
                        Text("Tilt Speed: \(Int(coordinator.gimbal.tuning.tiltSpeed * 100))%")
                            .font(.caption)
                        Slider(value: $coordinator.gimbal.tuning.tiltSpeed, in: 0.1...1.0)
                    }

                    VStack(alignment: .leading) {
                        Text("Tracking Smoothness: \(Int(coordinator.gimbal.tuning.smoothness * 100))%")
                            .font(.caption)
                        Slider(value: $coordinator.gimbal.tuning.smoothness, in: 0.1...1.0)
                    }

                    Toggle("Invert Pan Axis", isOn: $coordinator.gimbal.tuning.invertPan)
                    Toggle("Invert Tilt Axis", isOn: $coordinator.gimbal.tuning.invertTilt)

                    if coordinator.gimbal.calibrationStep == 0 {
                        Button("Start 6-Side Horizon Calibration") {
                            coordinator.gimbal.startSixSideCalibration()
                        }
                    } else {
                        HStack {
                            Text("Calibration Side \(coordinator.gimbal.calibrationStep) of 6")
                                .font(.subheadline.bold())
                            Spacer()
                            Button("Next Side") {
                                coordinator.gimbal.advanceCalibrationStep()
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }

                // 4. Hohem Joy Moment Templates
                Section("Moment Templates") {
                    ForEach(coordinator.creative.momentTemplates) { template in
                        Button {
                            coordinator.creative.applyMomentTemplate(
                                template,
                                camera: coordinator.camera,
                                gimbal: coordinator.gimbal,
                                monitoringState: &coordinator.monitoringState
                            )
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(template.title)
                                    .font(.headline)
                                    .foregroundColor(.primary)
                                Text(template.subtitle)
                                    .font(.caption)
                                    .foregroundColor(.yellow)
                                Text(template.instructions)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                // 5. BLE GATT Inspector & Packet Mapper
                Section("Protocol Engineering (SX3 BLE Mapper)") {
                    Button("Open GATT Inspector & Hex Mapper") {
                        showGATTInspector = true
                    }
                    Text("Hohem does not publish a public BLE SDK for X3 SE. Use the GATT Inspector to bind discovered write/notify UUIDs and hex packets.")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Hohem iSteady X3 SE")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showGATTInspector) {
                GATTInspectorView(gimbal: coordinator.gimbal)
            }
        }
    }
}
