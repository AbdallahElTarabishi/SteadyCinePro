import Foundation
import Vision
import AVFoundation
import CoreGraphics
import Combine

enum TrackingMode: String, CaseIterable, Identifiable {
    case off = "Off"
    case face = "Face AI"
    case object = "Object Box"

    var id: String { rawValue }
}

enum TrackingStatus: String {
    case idle = "Idle"
    case searching = "Searching…"
    case locked = "Locked"
    case lost = "Lost"
}

enum DetectedHandGesture: String {
    case none = ""
    case openPalm = "Palm (Rec)"
    case victoryPeace = "Peace (Track)"
}

@MainActor
final class VisionTrackingEngine: ObservableObject {
    @Published var mode: TrackingMode = .off
    @Published var gestureControlEnabled: Bool = true
    @Published var trackedRectNormalized: CGRect? = nil // Vision normalized (origin bottom-left)
    @Published var panError: Double = 0.0
    @Published var tiltError: Double = 0.0
    @Published var lastGesture: DetectedHandGesture = .none
    @Published var gestureCountdownText: String? = nil
    @Published var status: TrackingStatus = .idle
    @Published var detectionFPS: Int = 0
    @Published var lastError: String? = nil

    var onGestureRecordToggle: (() -> Void)?
    var onGestureTrackingToggle: (() -> Void)?

    private nonisolated(unsafe) let sequenceHandler = VNSequenceRequestHandler()
    private nonisolated(unsafe) var objectObservation: VNDetectedObjectObservation?
    private nonisolated(unsafe) var frameCounter = 0
    private nonisolated(unsafe) var detectionFrameCounter = 0
    private nonisolated(unsafe) var lastGestureTriggerTime: Date = .distantPast
    private nonisolated(unsafe) var lastDetectionTime: Date = .distantPast
    private var countdownTask: Task<Void, Never>?

    /// User-drawn selection rectangle while dragging (in Vision normalized coords, bottom-left origin).
    @Published var selectionRectNormalized: CGRect? = nil
    @Published var isSelecting: Bool = false

    func selectObjectToTrack(normalizedVisionRect: CGRect) {
        let clamped = normalizedVisionRect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard clamped.width > 0.02, clamped.height > 0.02 else {
            lastError = "Selection too small"
            return
        }
        mode = .object
        objectObservation = VNDetectedObjectObservation(boundingBox: clamped)
        trackedRectNormalized = clamped
        status = .searching
        lastError = nil
    }

    func clearTracking() {
        mode = .off
        objectObservation = nil
        trackedRectNormalized = nil
        selectionRectNormalized = nil
        isSelecting = false
        panError = 0
        tiltError = 0
        status = .idle
        lastError = nil
    }

    nonisolated func processFrame(
        sampleBuffer: CMSampleBuffer,
        activeMode: TrackingMode,
        gesturesEnabled: Bool
    ) {
        frameCounter += 1
        // Process at ~30fps effective (every other frame) to save power
        guard frameCounter % 2 == 0,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }

        detectionFrameCounter += 1
        let now = Date()
        let elapsed = now.timeIntervalSince(lastDetectionTime)
        if elapsed >= 1.0 {
            let fps = Int(Double(detectionFrameCounter) / elapsed)
            Task { @MainActor in self.detectionFPS = fps }
            detectionFrameCounter = 0
            lastDetectionTime = now
        }

        // 1. Face or Object Tracking
        if activeMode == .face {
            let faceReq = VNDetectFaceRectanglesRequest()
            faceReq.revision = VNDetectFaceRectanglesRequestRevision1
            do {
                try sequenceHandler.perform([faceReq], on: pixelBuffer, orientation: .right)
                let box = faceReq.results?.first?.boundingBox
                if box != nil {
                    Task { @MainActor in self.status = .locked }
                } else {
                    Task { @MainActor in self.status = .searching }
                }
                updateTrackingResult(box: box)
            } catch {
                Task { @MainActor in
                    self.lastError = "Face detect: \(error.localizedDescription)"
                    self.status = .lost
                }
            }
        } else if activeMode == .object, let obs = objectObservation {
            let trackReq = VNTrackObjectRequest(detectedObjectObservation: obs)
            trackReq.trackingLevel = .accurate
            do {
                try sequenceHandler.perform([trackReq], on: pixelBuffer, orientation: .right)
                if let result = trackReq.results?.first as? VNDetectedObjectObservation, result.confidence > 0.3 {
                    objectObservation = result
                    updateTrackingResult(box: result.boundingBox)
                    Task { @MainActor in self.status = .locked }
                } else {
                    updateTrackingResult(box: nil)
                    Task { @MainActor in self.status = .lost }
                }
            } catch {
                Task { @MainActor in
                    self.lastError = "Track: \(error.localizedDescription)"
                    self.status = .lost
                }
            }
        } else {
            Task { @MainActor in
                if self.trackedRectNormalized != nil {
                    self.trackedRectNormalized = nil
                    self.panError = 0
                    self.tiltError = 0
                }
            }
        }

        // 2. Hand Gesture Recognition (every 8th frame)
        if gesturesEnabled && frameCounter % 8 == 0 {
            detectHandGesture(in: pixelBuffer)
        }
    }

    nonisolated private func updateTrackingResult(box: CGRect?) {
        Task { @MainActor in
            self.trackedRectNormalized = box
            if let box {
                // Center error in -1...1
                let centerX = box.midX
                let centerY = box.midY
                self.panError = Double((centerX - 0.5) * 2.0)
                self.tiltError = Double((centerY - 0.5) * 2.0)
            } else {
                self.panError = 0
                self.tiltError = 0
            }
        }
    }

    nonisolated private func detectHandGesture(in pixelBuffer: CVPixelBuffer) {
        let now = Date()
        guard now.timeIntervalSince(lastGestureTriggerTime) > 3.5 else { return }

        let handReq = VNDetectHumanHandPoseRequest()
        handReq.maximumHandCount = 1
        try? sequenceHandler.perform([handReq], on: pixelBuffer, orientation: .right)

        guard let obs = handReq.results?.first,
              let points = try? obs.recognizedPoints(.all) else {
            return
        }

        let isExtended: (VNHumanHandPoseObservation.JointName, VNHumanHandPoseObservation.JointName) -> Bool = { tip, pip in
            guard let tipPt = points[tip], let pipPt = points[pip],
                  tipPt.confidence > 0.4, pipPt.confidence > 0.4 else { return false }
            return tipPt.location.y > pipPt.location.y + 0.04
        }

        let indexUp = isExtended(.indexTip, .indexPIP)
        let middleUp = isExtended(.middleTip, .middlePIP)
        let ringUp = isExtended(.ringTip, .ringPIP)
        let pinkyUp = isExtended(.littleTip, .littlePIP)

        var detected: DetectedHandGesture = .none
        if indexUp && middleUp && ringUp && pinkyUp {
            detected = .openPalm
        } else if indexUp && middleUp && !ringUp && !pinkyUp {
            detected = .victoryPeace
        }

        guard detected != .none else { return }
        lastGestureTriggerTime = now

        Task { @MainActor in
            self.triggerGestureAction(detected)
        }
    }

    private func triggerGestureAction(_ gesture: DetectedHandGesture) {
        lastGesture = gesture
        countdownTask?.cancel()

        switch gesture {
        case .openPalm:
            countdownTask = Task {
                for sec in stride(from: 3, through: 1, by: -1) {
                    self.gestureCountdownText = "✋ \(sec)..."
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    if Task.isCancelled { return }
                }
                self.gestureCountdownText = nil
                self.onGestureRecordToggle?()
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                self.lastGesture = .none
            }
        case .victoryPeace:
            self.gestureCountdownText = "✌️ AI Track"
            self.onGestureTrackingToggle?()
            countdownTask = Task {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                self.gestureCountdownText = nil
                self.lastGesture = .none
            }
        case .none:
            break
        }
    }
}
