import Foundation
import CoreMotion
import Combine
import AVFoundation

@MainActor
final class AppCoordinator: ObservableObject {
    @Published var camera = CameraEngine()
    @Published var monitoring = MonitoringPipeline()
    @Published var gimbal = HohemBLEManager()
    @Published var vision = VisionTrackingEngine()
    @Published var creative = CreativeModeEngine()
    @Published var multicam = MulticamSyncManager()

    @Published var monitoringState = MonitoringToolsState()
    @Published var rollAngleDegrees: Double = 0.0
    @Published var cleanUIHideControls: Bool = false // Final Cut Camera clean mode

    // Sheet Presentation Flags
    @Published var showGimbalDrawer = false
    @Published var showMediaBrowser = false
    @Published var showFormatSettings = false
    @Published var showMulticamSheet = false
    @Published var showLUTImporter = false

    private let motionManager = CMMotionManager()
    private var cancellables = Set<AnyCancellable>()
    private nonisolated(unsafe) var latestMonitoringStateSnapshot = MonitoringToolsState()
    private nonisolated(unsafe) var latestTrackingMode: TrackingMode = .off
    private nonisolated(unsafe) var latestGesturesEnabled: Bool = true

    init() {
        setupPipelines()
        startHorizonMotionUpdates()
        forwardChildObjectChanges()
    }

    deinit {
        motionManager.stopDeviceMotionUpdates()
    }

    private func forwardChildObjectChanges() {
        [
            camera.objectWillChange,
            monitoring.objectWillChange,
            gimbal.objectWillChange,
            vision.objectWillChange,
            creative.objectWillChange,
            multicam.objectWillChange
        ].forEach { publisher in
            publisher
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in
                    self?.objectWillChange.send()
                }
                .store(in: &cancellables)
        }

        $monitoringState
            .sink { [weak self] newState in
                self?.latestMonitoringStateSnapshot = newState
            }
            .store(in: &cancellables)

        vision.$mode
            .sink { [weak self] newMode in
                self?.latestTrackingMode = newMode
            }
            .store(in: &cancellables)

        vision.$gestureControlEnabled
            .sink { [weak self] enabled in
                self?.latestGesturesEnabled = enabled
            }
            .store(in: &cancellables)
    }

    private func setupPipelines() {
        camera.onVideoSampleBuffer = { [weak self] sampleBuffer in
            guard let self else { return }
            self.monitoring.process(sampleBuffer: sampleBuffer, state: self.latestMonitoringStateSnapshot)
            self.vision.processFrame(
                sampleBuffer: sampleBuffer,
                activeMode: self.latestTrackingMode,
                gesturesEnabled: self.latestGesturesEnabled
            )
            if let img = self.monitoring.latestCIImage {
                Task { @MainActor in
                    self.multicam.broadcastPreview(ciImage: img, context: self.monitoring.ciContext)
                }
            }
        }

        // Feed Vision tracking pan/tilt errors directly to Hohem gimbal when active
        vision.$panError
            .combineLatest(vision.$tiltError)
            .sink { [weak self] panErr, tiltErr in
                guard let self else { return }
                guard self.vision.mode != .off,
                      self.gimbal.tuning.autoTrackEnabled,
                      self.gimbal.connectionState.isConnectedOrSimulated else {
                    return
                }
                self.gimbal.sendJoystick(pan: panErr * 0.85, tilt: -tiltErr * 0.75)
            }
            .store(in: &cancellables)

        vision.onGestureRecordToggle = { [weak self] in
            self?.camera.toggleRecording()
        }

        vision.onGestureTrackingToggle = { [weak self] in
            guard let self else { return }
            self.vision.mode = self.vision.mode == .face ? .off : .face
        }

        multicam.onRemoteCommand = { [weak self] cmd in
            guard let self else { return }
            switch cmd {
            case .toggleRecord:
                self.camera.toggleRecording()
            case .setISO(let iso):
                self.camera.autoExposure = false
                self.camera.isoValue = iso
                self.camera.applyExposureSettings()
            case .setWB(let kelvin):
                self.camera.autoWhiteBalance = false
                self.camera.kelvin = kelvin
                self.camera.applyWhiteBalanceSettings()
            case .recenterGimbal:
                self.gimbal.recenter()
            }
        }
    }

    private func startHorizonMotionUpdates() {
        guard motionManager.isDeviceMotionAvailable else { return }
        motionManager.deviceMotionUpdateInterval = 1.0 / 30.0
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let gravity = motion?.gravity else { return }
            let angle = atan2(gravity.y, gravity.x) * 180.0 / .pi
            // Normalize near 0° for landscape horizon
            let normalized = angle + 180.0
            let delta = normalized.truncatingRemainder(dividingBy: 90.0)
            let centered = delta > 45 ? delta - 90 : delta
            self?.rollAngleDegrees = centered
        }
    }
}
