import Foundation
import AVFoundation
import Photos
import Combine
import UIKit

@MainActor
final class CameraEngine: NSObject, ObservableObject {
    // MARK: - Published State (Blackmagic + Final Cut Style Telemetry)
    @Published var isSessionRunning = false
    @Published var isRecording = false
    @Published var recordingDuration: TimeInterval = 0
    @Published var permissionGranted = false
    @Published var statusMessage: String?

    @Published var activeLens: CameraLensOption = .wide
    @Published var resolution: ResolutionOption = .uhd4K
    @Published var frameRate: FrameRateOption = .fps24
    @Published var codec: VideoCodecOption = .hevc
    @Published var colorSpace: ColorSpaceOption = .rec709
    @Published var supportsAppleLog: Bool = false
    @Published var supportsProRes: Bool = false
    @Published var stabilizationEnabled: Bool = false // Off by default for Gimbal use!

    // Manual Exposure & Focus
    @Published var autoExposure: Bool = true
    @Published var shutterAngle180Lock: Bool = true
    @Published var isoValue: Float = 100
    @Published var minISO: Float = 50
    @Published var maxISO: Float = 3200
    @Published var shutterSpeedSeconds: Double = 1.0 / 48.0

    @Published var autoWhiteBalance: Bool = true
    @Published var kelvin: Float = 5600
    @Published var tint: Float = 0

    @Published var autoFocus: Bool = true
    @Published var focusPosition: Float = 0.5
    @Published var rackPoints: [RackFocusPoint] = [
        RackFocusPoint(id: "A", lensPosition: nil),
        RackFocusPoint(id: "B", lensPosition: nil),
        RackFocusPoint(id: "C", lensPosition: nil)
    ]

    @Published var zoomFactor: CGFloat = 1.0
    @Published var maxZoomFactor: CGFloat = 10.0

    // Audio & Storage
    @Published var audioReading = AudioLevelReading()
    @Published var freeStorageGB: Double = 0
    @Published var saveToPhotosLibrary: Bool = true
    @Published var recordedClips: [RecordedClipItem] = []

    // Live Frame Output Callback for Monitoring / Vision / Multicam
    nonisolated(unsafe) var onVideoSampleBuffer: ((CMSampleBuffer) -> Void)?

    // MARK: - AVFoundation Internals
    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.steadycine.camera.session", qos: .userInitiated)
    private let dataOutputQueue = DispatchQueue(label: "com.steadycine.camera.data", qos: .userInteractive)
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private let videoDataOutput = AVCaptureVideoDataOutput()
    private let audioDataOutput = AVCaptureAudioDataOutput()
    private let movieFileOutput = AVCaptureMovieFileOutput()
    private let photoOutput = AVCapturePhotoOutput()

    private var activeDevice: AVCaptureDevice?
    private nonisolated(unsafe) let audioMeter = AudioMeter()
    private var recordingTimer: Timer?
    private var rackFocusTimer: Timer?
    private var photoContinuation: CheckedContinuation<UIImage?, Never>?

    override init() {
        super.init()
        refreshStorageInfo()
        loadRecordedClips()
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(deviceOrientationDidChange),
            name: UIDevice.orientationDidChangeNotification,
            object: nil
        )
    }

    deinit {
        recordingTimer?.invalidate()
        rackFocusTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
        UIDevice.current.endGeneratingDeviceOrientationNotifications()
        if session.isRunning {
            session.stopRunning()
        }
    }

    // MARK: - Lifecycle & Permissions
    func requestPermissionsAndStart() async {
        let videoStatus = AVCaptureDevice.authorizationStatus(for: .video)
        let audioStatus = AVCaptureDevice.authorizationStatus(for: .audio)

        var videoOK = videoStatus == .authorized
        if videoStatus == .notDetermined {
            videoOK = await AVCaptureDevice.requestAccess(for: .video)
        }

        var audioOK = audioStatus == .authorized
        if audioStatus == .notDetermined {
            audioOK = await AVCaptureDevice.requestAccess(for: .audio)
        }

        permissionGranted = videoOK && audioOK
        guard permissionGranted else {
            statusMessage = "Camera or Microphone permission denied. Enable in Settings."
            return
        }

        configureSession()
    }

    private func configureSession() {
        let initialRotationAngle = Self.rotationAngle(for: UIDevice.current.orientation) ?? 90
        let lens = activeLens
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            self.session.sessionPreset = .inputPriority

            // Video Input
            if let device = self.discoverDevice(for: lens) {
                do {
                    let input = try AVCaptureDeviceInput(device: device)
                    if self.session.canAddInput(input) {
                        self.session.addInput(input)
                        self.videoInput = input
                        self.activeDevice = device
                    }
                } catch {
                    Task { @MainActor in self.statusMessage = "Camera error: \(error.localizedDescription)" }
                }
            }

            // Audio Input
            if let mic = AVCaptureDevice.default(for: .audio) {
                do {
                    let aInput = try AVCaptureDeviceInput(device: mic)
                    if self.session.canAddInput(aInput) {
                        self.session.addInput(aInput)
                        self.audioInput = aInput
                    }
                } catch {
                    Task { @MainActor in self.statusMessage = "Mic error: \(error.localizedDescription)" }
                }
            }

            // Video Data Output (Live Scopes, LUTs, Vision Tracking)
            self.videoDataOutput.alwaysDiscardsLateVideoFrames = true
            self.videoDataOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            self.videoDataOutput.setSampleBufferDelegate(self, queue: self.dataOutputQueue)
            if self.session.canAddOutput(self.videoDataOutput) {
                self.session.addOutput(self.videoDataOutput)
            }

            // Audio Data Output (Live Meters)
            self.audioDataOutput.setSampleBufferDelegate(self, queue: self.dataOutputQueue)
            if self.session.canAddOutput(self.audioDataOutput) {
                self.session.addOutput(self.audioDataOutput)
            }

            // Movie File Output
            if self.session.canAddOutput(self.movieFileOutput) {
                self.session.addOutput(self.movieFileOutput)
            }

            // Photo Output (Panorama / Gesture Still)
            if self.session.canAddOutput(self.photoOutput) {
                self.session.addOutput(self.photoOutput)
            }

            self.session.commitConfiguration()
            self.applyRotationAngle(initialRotationAngle)
            self.applyActiveDeviceFormatAndCodec()

            if !self.session.isRunning {
                self.session.startRunning()
            }

            Task { @MainActor in
                self.isSessionRunning = self.session.isRunning
                self.syncDeviceCapabilities()
            }
        }
    }

    private func discoverDevice(for lens: CameraLensOption) -> AVCaptureDevice? {
        if let exact = AVCaptureDevice.default(lens.deviceType, for: .video, position: lens.position) {
            return exact
        }
        return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: lens.position)
    }

    func switchLens(_ lens: CameraLensOption) {
        activeLens = lens
        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard let newDevice = self.discoverDevice(for: lens) else { return }

            self.session.beginConfiguration()
            if let oldInput = self.videoInput {
                self.session.removeInput(oldInput)
            }
            do {
                let newInput = try AVCaptureDeviceInput(device: newDevice)
                if self.session.canAddInput(newInput) {
                    self.session.addInput(newInput)
                    self.videoInput = newInput
                    self.activeDevice = newDevice
                }
            } catch {
                Task { @MainActor in self.statusMessage = "Failed switching lens: \(error.localizedDescription)" }
            }
            self.session.commitConfiguration()
            self.applyActiveDeviceFormatAndCodec()

            Task { @MainActor in
                self.zoomFactor = 1.0
                self.syncDeviceCapabilities()
            }
        }
    }

    func toggleFrontRearCamera() {
        switchLens(activeLens == .front ? .wide : .front)
    }

    func updateFormat(resolution: ResolutionOption? = nil, frameRate: FrameRateOption? = nil, codec: VideoCodecOption? = nil, colorSpace: ColorSpaceOption? = nil) {
        if let resolution { self.resolution = resolution }
        if let frameRate { self.frameRate = frameRate }
        if let codec { self.codec = codec }
        if let colorSpace { self.colorSpace = colorSpace }

        if shutterAngle180Lock {
            shutterSpeedSeconds = 1.0 / Double(self.frameRate.rawValue * 2)
        }

        sessionQueue.async { [weak self] in
            self?.applyActiveDeviceFormatAndCodec()
        }
    }

    private func applyActiveDeviceFormatAndCodec() {
        guard let device = activeDevice else { return }
        let targetDims = resolution.dimensions
        let targetFPS = Double(frameRate.rawValue)
        let wantedColor = colorSpace
        let currentCodec = codec
        let isStabEnabled = stabilizationEnabled

        // Pick best matching format
        let matchingFormats = device.formats.filter { format in
            let desc = format.formatDescription
            let dims = CMVideoFormatDescriptionGetDimensions(desc)
            let matchesSize = dims.width == targetDims.width && dims.height == targetDims.height
            let matchesFPS = format.videoSupportedFrameRateRanges.contains {
                $0.minFrameRate <= targetFPS && targetFPS <= $0.maxFrameRate
            }
            return matchesSize && matchesFPS
        }

        var chosenFormat = matchingFormats.first
        if wantedColor == .appleLog {
            if let logFormat = matchingFormats.first(where: { $0.supportedColorSpaces.contains(.appleLog) }) {
                chosenFormat = logFormat
            }
        } else if wantedColor == .hlgHDR {
            if let hlgFormat = matchingFormats.first(where: { $0.supportedColorSpaces.contains(.HLG_BT2020) }) {
                chosenFormat = hlgFormat
            }
        }

        do {
            try device.lockForConfiguration()
            if let chosenFormat {
                device.activeFormat = chosenFormat
                let frameDuration = CMTime(value: 1, timescale: CMTimeScale(frameRate.rawValue))
                device.activeVideoMinFrameDuration = frameDuration
                device.activeVideoMaxFrameDuration = frameDuration

                switch wantedColor {
                case .appleLog:
                    if chosenFormat.supportedColorSpaces.contains(.appleLog) {
                        device.activeColorSpace = .appleLog
                    }
                case .hlgHDR:
                    if chosenFormat.supportedColorSpaces.contains(.HLG_BT2020) {
                        device.activeColorSpace = .HLG_BT2020
                    }
                case .rec709:
                    if chosenFormat.supportedColorSpaces.contains(.sRGB) {
                        device.activeColorSpace = .sRGB
                    }
                }
            }
            device.unlockForConfiguration()
        } catch {
            Task { @MainActor in self.statusMessage = "Format error: \(error.localizedDescription)" }
        }

        // Apply video connection settings (stabilization + codec)
        if let connection = movieFileOutput.connection(with: .video) {
            if connection.isVideoStabilizationSupported {
                connection.preferredVideoStabilizationMode = isStabEnabled ? .cinematic : .off
            }
            let availableCodecs = movieFileOutput.availableVideoCodecTypes
            let desiredCodec = currentCodec.avCodecType
            if availableCodecs.contains(desiredCodec) {
                movieFileOutput.setOutputSettings([AVVideoCodecKey: desiredCodec], for: connection)
            } else if availableCodecs.contains(.hevc) {
                movieFileOutput.setOutputSettings([AVVideoCodecKey: AVVideoCodecType.hevc], for: connection)
            }
        }

        applyExposureSettings()
        applyWhiteBalanceSettings()
        applyFocusSettings()
    }

    private func syncDeviceCapabilities() {
        guard let device = activeDevice else { return }
        minISO = device.activeFormat.minISO
        maxISO = device.activeFormat.maxISO
        isoValue = max(minISO, min(maxISO, device.iso))
        maxZoomFactor = min(12.0, device.activeFormat.videoMaxZoomFactor)
        supportsAppleLog = device.formats.contains { $0.supportedColorSpaces.contains(.appleLog) }
        supportsProRes = movieFileOutput.availableVideoCodecTypes.contains(.proRes422)
    }

    // MARK: - Manual Exposure / WB / Focus / Servo Zoom
    func applyExposureSettings() {
        let isAuto = autoExposure
        let iso = isoValue
        let shutter = shutterSpeedSeconds
        sessionQueue.async { [weak self] in
            guard let self, let device = self.activeDevice else { return }
            do {
                try device.lockForConfiguration()
                if isAuto {
                    if device.isExposureModeSupported(.continuousAutoExposure) {
                        device.exposureMode = .continuousAutoExposure
                    }
                } else if device.isExposureModeSupported(.custom) {
                    let clampedISO = max(device.activeFormat.minISO, min(device.activeFormat.maxISO, iso))
                    let minDur = CMTimeGetSeconds(device.activeFormat.minExposureDuration)
                    let maxDur = CMTimeGetSeconds(device.activeFormat.maxExposureDuration)
                    let clampedSec = max(minDur, min(maxDur, shutter))
                    let duration = CMTimeMakeWithSeconds(clampedSec, preferredTimescale: 1_000_000)
                    device.setExposureModeCustom(duration: duration, iso: clampedISO)
                }
                device.unlockForConfiguration()
            } catch { }
        }
    }

    func applyWhiteBalanceSettings() {
        let isAuto = autoWhiteBalance
        let k = kelvin
        let t = tint
        sessionQueue.async { [weak self] in
            guard let self, let device = self.activeDevice else { return }
            do {
                try device.lockForConfiguration()
                if isAuto {
                    if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                        device.whiteBalanceMode = .continuousAutoWhiteBalance
                    }
                } else if device.isWhiteBalanceModeSupported(.locked) {
                    let tempAndTint = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(
                        temperature: k,
                        tint: t
                    )
                    var gains = device.deviceWhiteBalanceGains(for: tempAndTint)
                    let maxGain = device.maxWhiteBalanceGain
                    gains.redGain = max(1.0, min(maxGain, gains.redGain))
                    gains.greenGain = max(1.0, min(maxGain, gains.greenGain))
                    gains.blueGain = max(1.0, min(maxGain, gains.blueGain))
                    device.setWhiteBalanceModeLocked(with: gains)
                }
                device.unlockForConfiguration()
            } catch { }
        }
    }

    func applyFocusSettings() {
        let isAuto = autoFocus
        let pos = focusPosition
        sessionQueue.async { [weak self] in
            guard let self, let device = self.activeDevice else { return }
            do {
                try device.lockForConfiguration()
                if isAuto {
                    if device.isFocusModeSupported(.continuousAutoFocus) {
                        device.focusMode = .continuousAutoFocus
                    }
                } else if device.isFocusModeSupported(.locked) {
                    let clamped = max(0.0, min(1.0, pos))
                    device.setFocusModeLocked(lensPosition: clamped)
                }
                device.unlockForConfiguration()
            } catch { }
        }
    }

    func tapToFocusAndExpose(at normalizedPoint: CGPoint) {
        let isAutoExp = autoExposure
        sessionQueue.async { [weak self] in
            guard let self, let device = self.activeDevice else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported {
                    device.focusPointOfInterest = normalizedPoint
                    device.focusMode = .autoFocus
                }
                if isAutoExp && device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = normalizedPoint
                    device.exposureMode = .autoExpose
                }
                device.unlockForConfiguration()
                Task { @MainActor in
                    self.autoFocus = true
                }
            } catch { }
        }
    }

    // Blackmagic-inspired 3-Point Rack Focus
    func saveRackFocusPoint(index: Int) {
        guard rackPoints.indices.contains(index) else { return }
        let current = activeDevice?.lensPosition ?? focusPosition
        rackPoints[index].lensPosition = current
    }

    func pullRackFocus(to index: Int, duration: TimeInterval = 1.2) {
        guard rackPoints.indices.contains(index),
              let target = rackPoints[index].lensPosition else { return }
        autoFocus = false
        let start = focusPosition
        let steps = 40
        let interval = duration / Double(steps)
        var step = 0

        rackFocusTimer?.invalidate()
        rackFocusTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            step += 1
            let t = min(1.0, Float(step) / Float(steps))
            // Smoothstep easing
            let eased = t * t * (3.0 - 2.0 * t)
            Task { @MainActor in
                self.focusPosition = start + (target - start) * eased
                self.applyFocusSettings()
            }
            if step >= steps {
                timer.invalidate()
            }
        }
    }

    // Final Cut Camera-inspired Smooth Servo Zoom
    func setZoom(factor: CGFloat, animatedRampRate: Float? = nil) {
        let clamped = max(1.0, min(maxZoomFactor, factor))
        zoomFactor = clamped
        sessionQueue.async { [weak self] in
            guard let self, let device = self.activeDevice else { return }
            do {
                try device.lockForConfiguration()
                if let rate = animatedRampRate {
                    device.ramp(toVideoZoomFactor: clamped, withRate: rate)
                } else {
                    device.cancelVideoZoomRamp()
                    device.videoZoomFactor = clamped
                }
                device.unlockForConfiguration()
            } catch { }
        }
    }

    func cancelZoomRamp() {
        sessionQueue.async { [weak self] in
            guard let device = self?.activeDevice else { return }
            do {
                try device.lockForConfiguration()
                device.cancelVideoZoomRamp()
                let current = device.videoZoomFactor
                device.unlockForConfiguration()
                Task { @MainActor in self?.zoomFactor = current }
            } catch { }
        }
    }

    // MARK: - Recording & Photo Capture
    func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    func startRecording() {
        guard !isRecording, isSessionRunning else { return }
        let fileURL = makeClipURL()
        if let connection = movieFileOutput.connection(with: .video) {
            updateConnectionOrientation(connection)
        }
        movieFileOutput.startRecording(to: fileURL, recordingDelegate: self)
        isRecording = true
        recordingDuration = 0
        recordingTimer?.invalidate()
        recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.recordingDuration += 0.2
            }
        }
    }

    func stopRecording() {
        guard isRecording else { return }
        movieFileOutput.stopRecording()
        recordingTimer?.invalidate()
        recordingTimer = nil
    }

    func captureStillPhoto() async -> UIImage? {
        await withCheckedContinuation { continuation in
            self.photoContinuation = continuation
            if let connection = photoOutput.connection(with: .video) {
                updateConnectionOrientation(connection)
            }
            let settings = AVCapturePhotoSettings()
            photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    private func updateConnectionOrientation(_ connection: AVCaptureConnection) {
        guard let angle = Self.rotationAngle(for: UIDevice.current.orientation) else { return }
        if connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
    }

    @objc private func deviceOrientationDidChange() {
        guard let angle = Self.rotationAngle(for: UIDevice.current.orientation) else { return }
        sessionQueue.async { [weak self] in
            self?.applyRotationAngle(angle)
        }
    }

    private func applyRotationAngle(_ angle: CGFloat) {
        let connections = [
            videoDataOutput.connection(with: .video),
            movieFileOutput.connection(with: .video),
            photoOutput.connection(with: .video)
        ]
        for connection in connections.compactMap({ $0 }) where connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
    }

    private static func rotationAngle(for orientation: UIDeviceOrientation) -> CGFloat? {
        switch orientation {
        case .portrait: return 90
        case .portraitUpsideDown: return 270
        case .landscapeRight: return 0
        case .landscapeLeft: return 180
        default: return nil
        }
    }

    private func clipsDirectory() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("SteadyCineClips", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeClipURL() -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let ext = codec.isProRes ? "mov" : "mp4"
        return clipsDirectory().appendingPathComponent("SC_\(formatter.string(from: Date())).\(ext)")
    }

    func loadRecordedClips() {
        let dir = clipsDirectory()
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.creationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        let currentResolution = resolution.shortLabel
        let currentFPS = frameRate.rawValue

        let items: [RecordedClipItem] = urls.compactMap { url in
            let ext = url.pathExtension.lowercased()
            guard ext == "mov" || ext == "mp4" else { return nil }
            let vals = try? url.resourceValues(forKeys: [.creationDateKey, .fileSizeKey])
            let asset = AVURLAsset(url: url)
            let seconds = CMTimeGetSeconds(asset.duration)
            return RecordedClipItem(
                id: UUID(),
                url: url,
                createdAt: vals?.creationDate ?? Date(),
                durationSeconds: seconds.isFinite ? seconds : 0,
                fileSizeBytes: Int64(vals?.fileSize ?? 0),
                codecLabel: ext == "mov" ? "ProRes" : "HEVC/H264",
                resolutionLabel: currentResolution,
                fps: currentFPS
            )
        }.sorted { $0.createdAt > $1.createdAt }

        recordedClips = items
    }

    func refreshStorageInfo() {
        if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
           let freeBytes = attrs[.systemFreeSize] as? Int64 {
            freeStorageGB = Double(freeBytes) / 1_073_741_824.0
        }
    }
}

// MARK: - Sample Buffer & Recording Delegates
extension CameraEngine: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === videoDataOutput {
            onVideoSampleBuffer?(sampleBuffer)
        } else if output === audioDataOutput {
            let reading = audioMeter.analyze(sampleBuffer: sampleBuffer)
            Task { @MainActor in
                self.audioReading = reading
            }
        }
    }
}

extension CameraEngine: AVCaptureFileOutputRecordingDelegate {
    nonisolated func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        Task { @MainActor in
            self.isRecording = false
            self.recordingTimer?.invalidate()
            self.recordingTimer = nil
            self.refreshStorageInfo()
            self.loadRecordedClips()

            if let error {
                self.statusMessage = "Recording finished with note: \(error.localizedDescription)"
                return
            }

            if self.saveToPhotosLibrary {
                PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                    guard status == .authorized || status == .limited else { return }
                    PHPhotoLibrary.shared().performChanges {
                        PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: outputFileURL)
                    }
                }
            }
        }
    }
}

extension CameraEngine: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = photo.fileDataRepresentation()
        let image = data.flatMap { UIImage(data: $0) }
        Task { @MainActor in
            if let image, self.saveToPhotosLibrary {
                UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
            }
            self.photoContinuation?.resume(returning: image)
            self.photoContinuation = nil
        }
    }
}
