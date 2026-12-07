import SwiftUI

struct MulticamSheetView: View {
    @ObservedObject var coordinator: AppCoordinator
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Picker("Device Role", selection: Binding(
                    get: { coordinator.multicam.role },
                    set: { role in
                        if coordinator.multicam.isActive {
                            coordinator.multicam.start(role: role)
                        } else {
                            coordinator.multicam.role = role
                        }
                    }
                )) {
                    ForEach(MulticamRole.allCases) { r in
                        Text(r.rawValue).tag(r)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                HStack {
                    Button(coordinator.multicam.isActive ? "Stop Wireless Link" : "Start Live Multicam Link") {
                        if coordinator.multicam.isActive {
                            coordinator.multicam.stop()
                        } else {
                            coordinator.multicam.start(role: coordinator.multicam.role)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(coordinator.multicam.isActive ? .red : .cyan)
                }

                if !coordinator.multicam.connectedPeers.isEmpty {
                    Text("Connected: \(coordinator.multicam.connectedPeers.joined(separator: ", "))")
                        .font(.caption.monospaced())
                        .foregroundColor(.green)
                } else if coordinator.multicam.isActive {
                    Text("Searching nearby iPhone/iPad running SteadyCine Pro on Wi-Fi / P2P...")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }

                if coordinator.multicam.role == .director {
                    if let remoteImg = coordinator.multicam.remotePreviewImage {
                        Image(uiImage: remoteImg)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 240)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .padding(.horizontal)
                    } else {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.black.opacity(0.4))
                            .frame(height: 180)
                            .overlay(Text("Waiting for Camera Feed...").foregroundColor(.gray))
                            .padding(.horizontal)
                    }

                    HStack(spacing: 12) {
                        Button("Remote REC / STOP") {
                            coordinator.multicam.sendCommand(.toggleRecord)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)

                        Button("Recenter Gimbal") {
                            coordinator.multicam.sendCommand(.recenterGimbal)
                        }
                        .buttonStyle(.bordered)
                    }
                }

                Spacer()
            }
            .padding(.top)
            .navigationTitle("Live Multicam & Remote")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}
