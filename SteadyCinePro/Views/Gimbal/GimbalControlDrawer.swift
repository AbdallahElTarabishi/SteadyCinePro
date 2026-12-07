import SwiftUI

struct GimbalControlDrawer: View {
    @ObservedObject var coordinator: AppCoordinator
    @Environment(\.dismiss) private var dismiss
    @State private var showGATTInspector = false
    @State private var showCommandTester = false
    @State private var joystickOffset: CGSize = .zero
    @State private var rollOffset: CGFloat = 0

    var body: some View {
        NavigationStack {
            List {
                connectionSection
                telemetrySection
                stabilizerModesSection
                motorTuningSection
                fillLightSection
                calibrationSection
                momentTemplatesSection
                commandTesterSection
                protocolEngineeringSection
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
            .sheet(isPresented: $showCommandTester) {
                CommandTesterView(gimbal: coordinator.gimbal)
            }
        }
    }

    // MARK: - 1. Connection
    private var connectionSection: some View {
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
    }

    // MARK: - 2. Live Telemetry
    private var telemetrySection: some View {
        Section("Live Gimbal Telemetry") {
            HStack {
                telemetryChip(label: "Battery", value: batteryText, color: batteryColor)
                telemetryChip(label: "Pan", value: angleText(coordinator.gimbal.telemetry.panAngleDegrees), color: .blue)
                telemetryChip(label: "Tilt", value: angleText(coordinator.gimbal.telemetry.tiltAngleDegrees), color: .green)
                telemetryChip(label: "Roll", value: angleText(coordinator.gimbal.telemetry.rollAngleDegrees), color: .orange)
            }
            HStack {
                Button {
                    coordinator.gimbal.requestBattery()
                } label: {
                    Label("Refresh Battery", systemImage: "battery.100")
                }
                .buttonStyle(.bordered)

                Button {
                    coordinator.gimbal.requestAttitude()
                } label: {
                    Label("Refresh Angles", systemImage: "gyroscope")
                }
                .buttonStyle(.bordered)
            }
            Text("Last sent: \(coordinator.gimbal.lastCommandSent)")
                .font(.caption2.monospaced())
                .foregroundColor(.secondary)
        }
    }

    private var batteryText: String {
        if let p = coordinator.gimbal.telemetry.batteryPercent { return "\(p)%" }
        return "—"
    }

    private var batteryColor: Color {
        guard let p = coordinator.gimbal.telemetry.batteryPercent else { return .gray }
        if p > 50 { return .green }
        if p > 20 { return .yellow }
        return .red
    }

    private func angleText(_ value: Double?) -> String {
        guard let v = value else { return "—" }
        return String(format: "%.1f°", v)
    }

    private func telemetryChip(label: String, value: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundColor(color)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - 3. Stabilizer Modes & Virtual Joystick
    private var stabilizerModesSection: some View {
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
                // Interactive Virtual Joystick (Pan / Tilt)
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

            // Roll control slider
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Roll")
                        .font(.caption.bold())
                    Spacer()
                    Text(String(format: "%.0f", rollOffset))
                        .font(.caption.monospaced())
                        .foregroundColor(.orange)
                }
                Slider(value: $rollOffset, in: -100...100)
                    .tint(.orange)
                    .onChange(of: rollOffset) { _, newValue in
                        coordinator.gimbal.sendJoystick(pan: 0, tilt: 0, roll: Double(newValue) / 100.0)
                    }
                Button("Center Roll") {
                    withAnimation { rollOffset = 0 }
                    coordinator.gimbal.sendJoystick(pan: 0, tilt: 0, roll: 0)
                }
                .font(.caption)
            }
        }
    }

    // MARK: - 4. Motor Tuning & Calibration
    private var motorTuningSection: some View {
        Section("Motor Tuning & Calibration") {
            Toggle("AI Auto-Track Gimbal Output", isOn: $coordinator.gimbal.tuning.autoTrackEnabled)

            Picker("Startup Orientation", selection: $coordinator.gimbal.tuning.startupOrientation) {
                ForEach(GimbalStartupOrientation.allCases) { o in
                    Text(o.rawValue).tag(o)
                }
            }

            speedSlider(title: "Pan Speed", value: $coordinator.gimbal.tuning.panSpeed)
            speedSlider(title: "Tilt Speed", value: $coordinator.gimbal.tuning.tiltSpeed)
            speedSlider(title: "Roll Speed", value: $coordinator.gimbal.tuning.rollSpeed)
            speedSlider(title: "Follow Speed", value: $coordinator.gimbal.tuning.followSpeed)
            speedSlider(title: "Motor Strength", value: $coordinator.gimbal.tuning.motorStrength)
            speedSlider(title: "Tracking Smoothness", value: $coordinator.gimbal.tuning.smoothness)

            Toggle("Invert Pan Axis", isOn: $coordinator.gimbal.tuning.invertPan)
            Toggle("Invert Tilt Axis", isOn: $coordinator.gimbal.tuning.invertTilt)
            Toggle("Invert Roll Axis", isOn: $coordinator.gimbal.tuning.invertRoll)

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

            HStack {
                Button("Sleep") { coordinator.gimbal.sleep() }
                    .buttonStyle(.bordered)
                Button("Wake") { coordinator.gimbal.wake() }
                    .buttonStyle(.bordered)
            }
        }
    }

    private func speedSlider(title: String, value: Binding<Double>) -> some View {
        VStack(alignment: .leading) {
            Text("\(title): \(Int(value.wrappedValue * 100))%")
                .font(.caption)
            Slider(value: value, in: 0.1...1.0)
        }
    }

    // MARK: - 5. Fill Light
    private var fillLightSection: some View {
        Section("Magnetic Fill Light") {
            Toggle("Fill Light Enabled", isOn: Binding(
                get: { coordinator.gimbal.tuning.fillLightEnabled },
                set: { _ in coordinator.gimbal.toggleFillLight() }
            ))

            VStack(alignment: .leading) {
                Text("Brightness: \(Int(coordinator.gimbal.tuning.fillLightBrightness * 100))%")
                    .font(.caption)
                Slider(
                    value: Binding(
                        get: { coordinator.gimbal.tuning.fillLightBrightness },
                        set: { coordinator.gimbal.setFillLightBrightness($0) }
                    ),
                    in: 0.0...1.0
                )
                .tint(.yellow)
                .disabled(!coordinator.gimbal.tuning.fillLightEnabled)
            }
        }
    }

    // MARK: - 6. Calibration (already in motor tuning, but kept separate header for clarity)
    private var calibrationSection: some View {
        Section("Power & Quick Actions") {
            Button("Push All Settings to Gimbal") {
                coordinator.gimbal.pushAllSettings()
            }
            .buttonStyle(.borderedProminent)
            Text("Re-sends mode, speeds, motor strength & light settings over BLE.")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }

    // MARK: - 7. Moment Templates
    private var momentTemplatesSection: some View {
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
    }

    // MARK: - 8. Command Tester
    private var commandTesterSection: some View {
        Section("Command Tester") {
            Button("Open Command Tester") {
                showCommandTester = true
            }
            Text("Send any command individually to verify the hex mapping.")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }

    // MARK: - 9. Protocol Engineering
    private var protocolEngineeringSection: some View {
        Section("Protocol Engineering (SX3 BLE Mapper)") {
            Button("Open GATT Inspector & Hex Mapper") {
                showGATTInspector = true
            }
            Text("Hohem does not publish a public BLE SDK for X3 SE. Use the GATT Inspector to bind discovered write/notify UUIDs and hex packets, then verify each command in the Command Tester.")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }
}

// MARK: - Command Tester Sheet
struct CommandTesterView: View {
    @ObservedObject var gimbal: HohemBLEManager
    @Environment(\.dismiss) private var dismiss
    @State private var manualHex: String = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Send a Command") {
                    ForEach(GimbalCommandKey.allCases, id: \.self) { key in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(key.title)
                                    .font(.subheadline)
                                Text(key.rawValue)
                                    .font(.caption2.monospaced())
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Button("Send") {
                                if key.isParameterized {
                                    gimbal.sendParameterizedCommand(key, parameter: 0.5)
                                } else {
                                    gimbal.sendMappedCommand(key)
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }
                }

                Section("Manual Hex") {
                    TextField("e.g. AA 01 01 00 AB", text: $manualHex)
                        .textInputAutocapitalization(.characters)
                        .font(.system(.body, design: .monospaced))
                    Button("Send Raw Hex") {
                        gimbal.sendRawHex(manualHex)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(manualHex.isEmpty)
                }

                Section("Recent Packets") {
                    if gimbal.packetLogs.isEmpty {
                        Text("No packets yet.")
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(gimbal.packetLogs.prefix(30)) { entry in
                            VStack(alignment: .leading, spacing: 1) {
                                HStack {
                                    Text(entry.direction)
                                        .font(.caption2.bold())
                                        .foregroundColor(entry.direction.contains("TX") ? .cyan : entry.direction.contains("RX") ? .green : .orange)
                                    Spacer()
                                    Text(entry.timestamp, style: .time)
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                                Text(entry.detail)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(.primary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .navigationTitle("Command Tester")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
