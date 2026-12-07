import Foundation
import UIKit
import Combine

@MainActor
final class CreativeModeEngine: ObservableObject {
    @Published var activeMode: CreativeModeType = .standard
    @Published var isExecutingSequence = false
    @Published var progress: Double = 0.0
    @Published var guidancePrompt: String = ""

    // Dolly Zoom settings
    @Published var dollyDurationSeconds: Double = 6.0
    @Published var dollyDirectionZoomIn: Bool = true

    // Tracklapse settings
    @Published var tracklapseIntervalSeconds: Double = 1.0
    @Published var tracklapseTotalShots: Int = 60
    @Published var tracklapseWaypoints: [TracklapseWaypoint] = [
        TracklapseWaypoint(label: "Start", panOffset: -0.6, tiltOffset: 0.0, zoomFactor: 1.0),
        TracklapseWaypoint(label: "End", panOffset: 0.6, tiltOffset: 0.1, zoomFactor: 1.5)
    ]

    // Panorama state
    @Published var panoramaCapturedImages: [UIImage] = []
    @Published var panoramaTargetCount: Int = 5

    // Moment Templates (Hohem Joy inspired + Pro LUTs)
    let momentTemplates: [MomentTemplate] = [
        MomentTemplate(
            id: "cine_orbit",
            title: "Cinematic Orbit",
            subtitle: "24fps • 180° Shutter • Pan Follow",
            suggestedFPS: .fps24,
            suggestedMode: .pf,
            durationSeconds: 10,
            lutName: "Teal & Orange",
            instructions: "Keep subject centered with AI Face Track and circle slowly."
        ),
        MomentTemplate(
            id: "inception_vortex",
            title: "Inception Vortex",
            subtitle: "60fps • 360° Roll • Dramatic",
            suggestedFPS: .fps60,
            suggestedMode: .inception,
            durationSeconds: 8,
            lutName: "Kodak 2383",
            instructions: "Walk straight forward down a corridor while gimbal rotates 360°."
        ),
        MomentTemplate(
            id: "noir_reveal",
            title: "Noir Low-Angle Reveal",
            subtitle: "24fps • PTF Mode • Monochrome",
            suggestedFPS: .fps24,
            suggestedMode: .ptf,
            durationSeconds: 8,
            lutName: "Monochrome Noir",
            instructions: "Start low near the ground and tilt upward smoothly."
        ),
        MomentTemplate(
            id: "hyper_street",
            title: "Street Hyperlapse",
            subtitle: "Lock Mode • High Contrast",
            suggestedFPS: .fps30,
            suggestedMode: .lock,
            durationSeconds: 15,
            lutName: "Rec.709 Cinema",
            instructions: "Lock all axes (L) and walk at a steady pace."
        )
    ]

    private var sequenceTask: Task<Void, Never>?

    deinit {
        sequenceTask?.cancel()
    }

    func startDollyZoom(camera: CameraEngine) {
        stopSequence()
        activeMode = .dollyZoom
        isExecutingSequence = true
        progress = 0

        let startZoom: CGFloat = dollyDirectionZoomIn ? 1.0 : 3.2
        let endZoom: CGFloat = dollyDirectionZoomIn ? 3.2 : 1.0
        guidancePrompt = dollyDirectionZoomIn
            ? "Walk BACKWARD smoothly while lens zooms IN"
            : "Walk FORWARD smoothly while lens zooms OUT"

        camera.setZoom(factor: startZoom)
        if !camera.isRecording {
            camera.startRecording()
        }

        let totalSteps = 60
        let stepNs = UInt64((dollyDurationSeconds / Double(totalSteps)) * 1_000_000_000)

        sequenceTask = Task {
            for i in 1...totalSteps {
                if Task.isCancelled { break }
                let t = Double(i) / Double(totalSteps)
                let eased = t * t * (3.0 - 2.0 * t)
                let z = startZoom + (endZoom - startZoom) * CGFloat(eased)
                camera.setZoom(factor: z)
                self.progress = t
                try? await Task.sleep(nanoseconds: stepNs)
            }
            if camera.isRecording {
                camera.stopRecording()
            }
            self.isExecutingSequence = false
            self.guidancePrompt = "Dolly Zoom clip saved!"
        }
    }

    func startInception360(camera: CameraEngine, gimbal: HohemBLEManager) {
        stopSequence()
        activeMode = .inception
        isExecutingSequence = true
        progress = 0
        guidancePrompt = "Inception 360° active — walk forward steadily"

        gimbal.setMode(.inception)
        if !camera.isRecording {
            camera.startRecording()
        }

        sequenceTask = Task {
            let steps = 40
            for i in 1...steps {
                if Task.isCancelled { break }
                gimbal.sendMappedCommand(.rollRight)
                self.progress = Double(i) / Double(steps)
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            gimbal.sendMappedCommand(.stopMotors)
            if camera.isRecording {
                camera.stopRecording()
            }
            self.isExecutingSequence = false
            self.guidancePrompt = "Inception shot complete!"
        }
    }

    func startTracklapse(camera: CameraEngine, gimbal: HohemBLEManager) {
        stopSequence()
        activeMode = .tracklapse
        isExecutingSequence = true
        progress = 0
        guidancePrompt = "Tracklapse running (\(tracklapseTotalShots) shots)..."

        let startWP = tracklapseWaypoints.first ?? TracklapseWaypoint(label: "A", panOffset: -0.5, tiltOffset: 0)
        let endWP = tracklapseWaypoints.last ?? TracklapseWaypoint(label: "B", panOffset: 0.5, tiltOffset: 0)

        sequenceTask = Task {
            for shot in 0..<tracklapseTotalShots {
                if Task.isCancelled { break }
                let t = Double(shot) / Double(max(1, tracklapseTotalShots - 1))
                let pan = startWP.panOffset + (endWP.panOffset - startWP.panOffset) * t
                let tilt = startWP.tiltOffset + (endWP.tiltOffset - startWP.tiltOffset) * t
                let zoom = startWP.zoomFactor + (endWP.zoomFactor - startWP.zoomFactor) * CGFloat(t)

                gimbal.sendJoystick(pan: pan * 0.4, tilt: tilt * 0.4)
                camera.setZoom(factor: zoom)
                _ = await camera.captureStillPhoto()

                self.progress = Double(shot + 1) / Double(tracklapseTotalShots)
                self.guidancePrompt = "Tracklapse shot \(shot + 1)/\(tracklapseTotalShots)"
                try? await Task.sleep(nanoseconds: UInt64(tracklapseIntervalSeconds * 1_000_000_000))
            }
            gimbal.sendMappedCommand(.stopMotors)
            self.isExecutingSequence = false
            self.guidancePrompt = "Tracklapse photos saved to Photos!"
        }
    }

    func capturePanoramaStep(camera: CameraEngine, gimbal: HohemBLEManager) {
        activeMode = .panorama
        Task {
            if let img = await camera.captureStillPhoto() {
                panoramaCapturedImages.append(img)
                if panoramaCapturedImages.count < panoramaTargetCount {
                    gimbal.sendMappedCommand(.panRight)
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    gimbal.sendMappedCommand(.stopMotors)
                    guidancePrompt = "Captured \(panoramaCapturedImages.count)/\(panoramaTargetCount) — pan slightly right"
                } else {
                    guidancePrompt = "Panorama \(panoramaTargetCount) frames saved to Photos!"
                }
            }
        }
    }

    func resetPanorama() {
        panoramaCapturedImages.removeAll()
        guidancePrompt = "Tap Capture to begin \(panoramaTargetCount)-frame panorama"
    }

    func applyMomentTemplate(_ template: MomentTemplate, camera: CameraEngine, gimbal: HohemBLEManager, monitoringState: inout MonitoringToolsState) {
        activeMode = .moment
        camera.updateFormat(frameRate: template.suggestedFPS)
        gimbal.setMode(template.suggestedMode)
        monitoringState.lutPreviewEnabled = true
        monitoringState.selectedLUTName = template.lutName
        guidancePrompt = "\(template.title): \(template.instructions)"
    }

    func stopSequence() {
        sequenceTask?.cancel()
        sequenceTask = nil
        isExecutingSequence = false
    }
}
