import SwiftUI

struct GATTInspectorView: View {
    @ObservedObject var gimbal: HohemBLEManager
    @Environment(\.dismiss) private var dismiss
    @State private var manualHexInput: String = "AA 02 01 00 AC"
    @State private var jsonBuffer: String = ""
    @State private var showImportAlert = false
    @State private var importMessage = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Discovered GATT Services") {
                    if gimbal.discoveredServices.isEmpty {
                        Text("Connect to your SX3-* gimbal first to inspect live GATT services & characteristics.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(gimbal.discoveredServices) { svc in
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Service: \(svc.uuid.uuidString)")
                                    .font(.caption.monospaced().bold())
                                ForEach(svc.characteristics) { char in
                                    HStack {
                                        Text(char.uuid.uuidString)
                                            .font(.caption2.monospaced())
                                        Spacer()
                                        if char.canNotify {
                                            Text("NOTIFY")
                                                .font(.system(size: 9, weight: .bold))
                                                .padding(4)
                                                .background(Color.blue.opacity(0.2), in: Capsule())
                                        }
                                        if char.canWrite {
                                            Button("Bind Write") {
                                                gimbal.selectWriteCharacteristic(char.characteristic)
                                            }
                                            .font(.caption2.bold())
                                            .buttonStyle(.borderedProminent)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Section("Send Test Hex Packet") {
                    HStack {
                        TextField("Hex bytes (e.g. AA 02 01 00 AC)", text: $manualHexInput)
                            .font(.caption.monospaced())
                            .textInputAutocapitalization(.characters)
                        Button("Send") {
                            gimbal.sendRawHex(manualHexInput)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }

                Section("Live Packet Sniffer Log") {
                    if gimbal.packetLogs.isEmpty {
                        Text("No packets yet.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(gimbal.packetLogs.prefix(25)) { entry in
                            HStack(alignment: .top) {
                                Text(entry.direction)
                                    .font(.caption2.monospaced().bold())
                                    .foregroundColor(entry.direction == "RX" ? .green : (entry.direction == "TX" ? .cyan : .orange))
                                    .frame(width: 54, alignment: .leading)
                                Text(entry.detail)
                                    .font(.caption2.monospaced())
                            }
                        }
                    }
                }

                Section("Command Hex Table") {
                    ForEach(GimbalCommandKey.allCases) { key in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(key.title)
                                .font(.caption.bold())
                            HStack {
                                TextField("Hex", text: Binding(
                                    get: { gimbal.commandStore.profile.hexCommands[key.rawValue] ?? "" },
                                    set: { gimbal.commandStore.updateHex($0, for: key) }
                                ))
                                .font(.caption.monospaced())
                                .textFieldStyle(.roundedBorder)

                                Button("Test") {
                                    gimbal.sendMappedCommand(key)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }

                    Button("Reset Defaults", role: .destructive) {
                        gimbal.commandStore.resetDefaults()
                    }
                }

                Section("JSON Profile Backup / Share") {
                    Button("Load Current JSON") {
                        jsonBuffer = gimbal.commandStore.exportJSON()
                    }
                    TextEditor(text: $jsonBuffer)
                        .font(.caption2.monospaced())
                        .frame(height: 120)
                    Button("Import JSON Profile") {
                        let ok = gimbal.commandStore.importJSON(jsonBuffer)
                        importMessage = ok ? "Profile imported!" : "Invalid JSON format."
                        showImportAlert = true
                    }
                }
            }
            .navigationTitle("BLE GATT & Packet Mapper")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
            .alert("Protocol Import", isPresented: $showImportAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importMessage)
            }
        }
    }
}
