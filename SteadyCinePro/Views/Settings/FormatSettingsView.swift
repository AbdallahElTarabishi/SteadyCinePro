import SwiftUI

struct FormatSettingsView: View {
    @ObservedObject var coordinator: AppCoordinator
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Recording Format (Blackmagic & Final Cut Pro Spec)") {
                    Picker("Resolution", selection: Binding(
                        get: { coordinator.camera.resolution },
                        set: { coordinator.camera.updateFormat(resolution: $0) }
                    )) {
                        ForEach(ResolutionOption.allCases) { res in
                            Text(res.rawValue).tag(res)
                        }
                    }

                    Picker("Frame Rate", selection: Binding(
                        get: { coordinator.camera.frameRate },
                        set: { coordinator.camera.updateFormat(frameRate: $0) }
                    )) {
                        ForEach(FrameRateOption.allCases) { fps in
                            Text(fps.label).tag(fps)
                        }
                    }

                    Picker("Codec", selection: Binding(
                        get: { coordinator.camera.codec },
                        set: { coordinator.camera.updateFormat(codec: $0) }
                    )) {
                        ForEach(VideoCodecOption.allCases) { codec in
                            Text(codec.rawValue).tag(codec)
                        }
                    }

                    Picker("Color Space", selection: Binding(
                        get: { coordinator.camera.colorSpace },
                        set: { coordinator.camera.updateFormat(colorSpace: $0) }
                    )) {
                        ForEach(ColorSpaceOption.allCases) { cs in
                            Text(cs.rawValue).tag(cs)
                        }
                    }

                    HStack {
                        Text("Hardware Support")
                        Spacer()
                        Text("Log: \(coordinator.camera.supportsAppleLog ? "Yes" : "No") • ProRes: \(coordinator.camera.supportsProRes ? "Yes" : "No")")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Section("Gimbal & Stabilization") {
                    Toggle("In-Phone OIS/EIS Stabilization", isOn: Binding(
                        get: { coordinator.camera.stabilizationEnabled },
                        set: {
                            coordinator.camera.stabilizationEnabled = $0
                            coordinator.camera.updateFormat()
                        }
                    ))
                    Text("Recommended OFF when using Hohem iSteady X3 SE to prevent gimbal-versus-EIS micro-jitter.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Section("Monitoring Overlays") {
                    Picker("Frame Guides", selection: $coordinator.monitoringState.frameGuide) {
                        ForEach(FrameGuideRatio.allCases) { ratio in
                            Text(ratio.rawValue).tag(ratio)
                        }
                    }
                    Toggle("Rule of Thirds Grid", isOn: $coordinator.monitoringState.ruleOfThirdsEnabled)
                    Toggle("Artificial Horizon Level", isOn: $coordinator.monitoringState.horizonLevelEnabled)
                    Toggle("Live Luma Histogram", isOn: $coordinator.monitoringState.histogramEnabled)

                    VStack(alignment: .leading) {
                        Text("Zebra Threshold: \(Int(coordinator.monitoringState.zebraThreshold * 100))% IRE")
                            .font(.caption)
                        Slider(value: $coordinator.monitoringState.zebraThreshold, in: 0.65...0.98)
                    }
                }

                Section("Storage") {
                    Toggle("Auto-Save Clips to Apple Photos", isOn: $coordinator.camera.saveToPhotosLibrary)
                    HStack {
                        Text("Available Free Space")
                        Spacer()
                        Text(String(format: "%.1f GB", coordinator.camera.freeStorageGB))
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("Cinema & Monitor Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
