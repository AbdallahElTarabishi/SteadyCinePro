import SwiftUI

struct MonitoringOverlayView: View {
    @ObservedObject var coordinator: AppCoordinator

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Rule of Thirds Grid
                if coordinator.monitoringState.ruleOfThirdsEnabled {
                    Path { path in
                        let w = geo.size.width
                        let h = geo.size.height
                        path.move(to: CGPoint(x: w / 3, y: 0))
                        path.addLine(to: CGPoint(x: w / 3, y: h))
                        path.move(to: CGPoint(x: 2 * w / 3, y: 0))
                        path.addLine(to: CGPoint(x: 2 * w / 3, y: h))
                        path.move(to: CGPoint(x: 0, y: h / 3))
                        path.addLine(to: CGPoint(x: w, y: h / 3))
                        path.move(to: CGPoint(x: 0, y: 2 * h / 3))
                        path.addLine(to: CGPoint(x: w, y: 2 * h / 3))
                    }
                    .stroke(Color.white.opacity(0.18), lineWidth: 0.75)
                }

                // Frame Aspect Ratio Guides (2.39:1, 1.85:1, 9:16, etc.)
                if let targetAspect = coordinator.monitoringState.frameGuide.aspectRatio {
                    let viewAspect = geo.size.width / max(1, geo.size.height)
                    let guideSize: CGSize = {
                        if viewAspect > targetAspect {
                            let h = geo.size.height
                            return CGSize(width: h * targetAspect, height: h)
                        } else {
                            let w = geo.size.width
                            return CGSize(width: w, height: w / targetAspect)
                        }
                    }()

                    Rectangle()
                        .stroke(Color.white.opacity(0.55), lineWidth: 1.2)
                        .frame(width: guideSize.width, height: guideSize.height)
                }

                // Horizon Level Indicator
                if coordinator.monitoringState.horizonLevelEnabled {
                    let isLevel = abs(coordinator.rollAngleDegrees) < 1.2
                    ZStack {
                        Capsule()
                            .fill(isLevel ? Color.green : Color.white.opacity(0.7))
                            .frame(width: 72, height: 2)
                            .rotationEffect(.degrees(-coordinator.rollAngleDegrees))
                        Circle()
                            .stroke(Color.white.opacity(0.45), lineWidth: 1)
                            .frame(width: 10, height: 10)
                    }
                }

                // Vision AI Face / Object Tracking Box
                if let box = coordinator.vision.trackedRectNormalized {
                    let rect = CGRect(
                        x: box.minX * geo.size.width,
                        y: (1.0 - box.maxY) * geo.size.height,
                        width: box.width * geo.size.width,
                        height: box.height * geo.size.height
                    )

                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.yellow, lineWidth: 2)
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                        .overlay(
                            Text("AI LOCK")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color.yellow)
                                .foregroundColor(.black)
                                .position(x: rect.midX, y: max(12, rect.minY - 10))
                        )
                }

                // Gesture Countdown or Creative Guidance Banner
                VStack {
                    if let countdown = coordinator.vision.gestureCountdownText {
                        Text(countdown)
                            .font(.system(size: 30, weight: .black, design: .rounded))
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(.ultraThickMaterial, in: Capsule())
                            .foregroundColor(.yellow)
                    }

                    if !coordinator.creative.guidancePrompt.isEmpty {
                        HStack(spacing: 10) {
                            Text(coordinator.creative.guidancePrompt)
                                .font(.caption.bold())
                            if coordinator.creative.isExecutingSequence {
                                ProgressView(value: coordinator.creative.progress)
                                    .frame(width: 80)
                                    .tint(.pink)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.black.opacity(0.75), in: Capsule())
                        .foregroundColor(.white)
                    }
                }
                .padding(.top, 54)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .contentShape(Rectangle())
            .onTapGesture { location in
                let normX = location.x / max(1, geo.size.width)
                let normY = location.y / max(1, geo.size.height)
                if coordinator.vision.mode == .object {
                    // Vision origin is bottom-left
                    let box = CGRect(
                        x: max(0, normX - 0.08),
                        y: max(0, (1.0 - normY) - 0.08),
                        width: 0.16,
                        height: 0.16
                    )
                    coordinator.vision.selectObjectToTrack(normalizedVisionRect: box)
                } else {
                    coordinator.camera.tapToFocusAndExpose(at: CGPoint(x: normX, y: normY))
                }
            }
        }
        .allowsHitTesting(true)
    }
}
