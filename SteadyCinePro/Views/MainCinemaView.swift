import SwiftUI
import UniformTypeIdentifiers

struct MainCinemaView: View {
    @StateObject private var coordinator = AppCoordinator()
    @State private var selectedPopup: HUDPopupType? = nil

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // Live Metal / CoreImage Camera Monitor
            // (Pinch zoom & object selection gestures live on MonitoringOverlayView above)
            MetalPreviewView(pipeline: coordinator.monitoring)
                .ignoresSafeArea()

            // Red Tally Border when Recording (Blackmagic & Final Cut Pro style)
            if coordinator.camera.isRecording {
                RoundedRectangle(cornerRadius: 4)
                    .stroke(Color.red, lineWidth: 4)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            // Frame Guides, Horizon, AI Tracking Box, Gestures
            MonitoringOverlayView(coordinator: coordinator)

            // HUD Controls (collapsible for Clean Monitor Mode)
            VStack {
                if !coordinator.cleanUIHideControls {
                    TopTelemetryBar(coordinator: coordinator, selectedPopup: $selectedPopup)
                } else {
                    HStack {
                        Spacer()
                        Button {
                            withAnimation { coordinator.cleanUIHideControls = false }
                        } label: {
                            Image(systemName: "eye")
                                .padding(8)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        .padding()
                    }
                }

                // Live Histogram Scope (top-right under telemetry bar)
                if coordinator.monitoringState.histogramEnabled && !coordinator.cleanUIHideControls {
                    HStack {
                        Spacer()
                        ScopesPanelView(bins: coordinator.monitoring.histogramBins)
                            .padding(.trailing, 14)
                    }
                }

                Spacer()

                // Contextual Floating Wheel / Slider Popup
                if let popup = selectedPopup, !coordinator.cleanUIHideControls {
                    ExposureWheelSheet(coordinator: coordinator, popupType: popup) {
                        withAnimation { selectedPopup = nil }
                    }
                    .padding(.bottom, 6)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                if !coordinator.cleanUIHideControls {
                    BottomControlDock(coordinator: coordinator, selectedPopup: $selectedPopup)
                }
            }

            // Vertical Side Zoom Slider (Blackmagic / Final Cut style)
            if !coordinator.cleanUIHideControls {
                SideZoomSlider(
                    zoomFactor: Binding(
                        get: { coordinator.camera.zoomFactor },
                        set: { coordinator.camera.setZoom(factor: $0) }
                    ),
                    minZoom: 1.0,
                    maxZoom: max(2.0, coordinator.camera.maxZoomFactor)
                )
            }
        }
        .onHardwareShutter {
            coordinator.camera.toggleRecording()
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .task {
            await coordinator.camera.requestPermissionsAndStart()
        }
        .sheet(isPresented: $coordinator.showGimbalDrawer) {
            GimbalControlDrawer(coordinator: coordinator)
        }
        .sheet(isPresented: $coordinator.showFormatSettings) {
            FormatSettingsView(coordinator: coordinator)
        }
        .sheet(isPresented: $coordinator.showMediaBrowser) {
            MediaBrowserView(camera: coordinator.camera)
        }
        .sheet(isPresented: $coordinator.showMulticamSheet) {
            MulticamSheetView(coordinator: coordinator)
        }
        .fileImporter(
            isPresented: $coordinator.showLUTImporter,
            allowedContentTypes: [UTType(filenameExtension: "cube") ?? .data],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                try? coordinator.monitoring.importCubeLUT(from: url)
                coordinator.monitoringState.selectedLUTName = url.deletingPathExtension().lastPathComponent
                coordinator.monitoringState.lutPreviewEnabled = true
            }
        }
    }
}
