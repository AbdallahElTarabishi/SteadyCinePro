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

    var onGestureRecordToggle: (() -> Void)?
    var onGestureTrackingToggle: (() -> Void)?

    private nonisolated(unsafe) let sequenceHandler = VNSequenceRequestHandler()
    private nonisolated(unsafe) var objectObservation: VNDetectedObjectObservation?
    private nonisolated(unsafe) var frameCounter = 0
    private nonisolated(unsafe) var lastGestureTriggerTime: Date = .distantPast
    private var countdownTask: Task<Void, Never>?

    func selectObjectToTrack(normalizedVisionRect: CGRect) {
        mode = .object
        objectObservation = VNDetectedObjectObservation(boundingBox: normalizedVisionRect)
        trackedRectNormalized = normalizedVisionRect
    }

    func clearTracking() {
        mode = .off
        objectObservation = nil
        trackedRectNormalized = nil
        panError = 0
        tiltError = 0
    }

    nonisolated func processFrame(
        sampleBuffer: CMSampleBuffer,
        activeMode: TrackingMode,
        gesturesEnabled: Bool
    ) {
        frameCounter += 1
        guard frameCounter % 2 == 0,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }

        // 1. Face or Object Tracking
        if activeMode == .face {
            let faceReq = VNDetectFaceRectanglesRequest()
            try? sequenceHandler.perform([faceReq], on: pixelBuffer, orientation: .right)
            let box = faceReq.results?.first?.boundingBox
            updateTrackingResult(box: box)
        } else if activeMode == .object, let obs = objectObservation {
            let trackReq = VNTrackObjectRequest(detectedObjectObservation: obs)
            trackReq.trackingLevel = .accurate
            try? sequenceHandler.perform([trackReq], on: pixelBuffer, orientation: .right)
            if let result = trackReq.results?.first as? VNDetectedObjectObservation, result.confidence > 0.3 {
                objectObservation = result
                updateTrackingResult(box: result.boundingBox)
            } else {
                updateTrackingResult(box: nil)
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
