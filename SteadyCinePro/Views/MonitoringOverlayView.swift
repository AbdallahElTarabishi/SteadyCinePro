import SwiftUI

struct MonitoringOverlayView: View {
    @ObservedObject var coordinator: AppCoordinator
    @State private var lastPinchZoom: CGFloat = 1.0
    @State private var dragStart: CGPoint? = nil
    @State private var dragCurrent: CGPoint? = nil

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
                    let rect = visionRectToView(box, geo: geo.size)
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

                // User-drawn selection rectangle (Hohem Joy style)
                if coordinator.vision.isSelecting,
                   let start = dragStart, let current = dragCurrent {
                    let selRect = CGRect(
                        x: min(start.x, current.x),
                        y: min(start.y, current.y),
                        width: abs(current.x - start.x),
                        height: abs(current.y - start.y)
                    )
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.cyan, lineWidth: 2)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.cyan.opacity(0.12)))
                        .frame(width: selRect.width, height: selRect.height)
                        .position(x: selRect.midX, y: selRect.midY)
                } else if let selBox = coordinator.vision.selectionRectNormalized {
                    let rect = visionRectToView(selBox, geo: geo.size)
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.cyan.opacity(0.7), lineWidth: 1.5)
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                }

                // Tracking status badge
                if coordinator.vision.mode != .off {
                    VStack {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(statusColor)
                                .frame(width: 7, height: 7)
                            Text("\(coordinator.vision.mode.rawValue) • \(coordinator.vision.status.rawValue)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.6), in: Capsule())
                        .foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.top, 60)
                    .padding(.leading, 14)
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
            .gesture(
                // 1. Pinch to Zoom (Final Cut Camera style)
                MagnificationGesture()
                    .onChanged { scale in
                        // At gesture start (scale ≈ 1), anchor to current zoom
                        if abs(scale - 1.0) < 0.01 {
                            lastPinchZoom = coordinator.camera.zoomFactor
                        }
                        let newZoom = lastPinchZoom * scale
                        coordinator.camera.setZoom(factor: newZoom)
                    }
                    .onEnded { _ in
                        lastPinchZoom = coordinator.camera.zoomFactor
                    }
            )
            .simultaneousGesture(
                // 2. Drag to draw selection box (Hohem Joy style) — only in object mode
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        guard coordinator.vision.mode == .object else { return }
                        if dragStart == nil {
                            dragStart = value.startLocation
                            coordinator.vision.isSelecting = true
                        }
                        dragCurrent = value.location
                        updateSelectionRect(geo: geo.size)
                    }
                    .onEnded { value in
                        guard coordinator.vision.mode == .object else { return }
                        dragCurrent = value.location
                        if let start = dragStart {
                            let end = value.location
                            let sel = selectionVisionRect(from: start, to: end, geo: geo.size)
                            coordinator.vision.selectObjectToTrack(normalizedVisionRect: sel)
                            coordinator.vision.selectionRectNormalized = sel
                        }
                        coordinator.vision.isSelecting = false
                        dragStart = nil
                        dragCurrent = nil
                    }
            )
            .onTapGesture { location in
                let normX = location.x / max(1, geo.size.width)
                let normY = location.y / max(1, geo.size.height)
                if coordinator.vision.mode == .object {
                    // Quick select: tap creates a small box around the tap point
                    let box = CGRect(
                        x: max(0, normX - 0.08),
                        y: max(0, (1.0 - normY) - 0.08),
                        width: 0.16,
                        height: 0.16
                    )
                    coordinator.vision.selectObjectToTrack(normalizedVisionRect: box)
                    coordinator.vision.selectionRectNormalized = box
                } else {
                    coordinator.camera.tapToFocusAndExpose(at: CGPoint(x: normX, y: normY))
                }
            }
        }
        .allowsHitTesting(true)
        .onChange(of: coordinator.camera.activeLens) { _, _ in
            lastPinchZoom = 1.0
        }
    }

    private var statusColor: Color {
        switch coordinator.vision.status {
        case .locked: return .green
        case .searching: return .yellow
        case .lost: return .red
        case .idle: return .gray
        }
    }

    private func visionRectToView(_ box: CGRect, geo: CGSize) -> CGRect {
        CGRect(
            x: box.minX * geo.width,
            y: (1.0 - box.maxY) * geo.height,
            width: box.width * geo.width,
            height: box.height * geo.height
        )
    }

    private func updateSelectionRect(geo: CGSize) {
        guard let start = dragStart, let current = dragCurrent else { return }
        let sel = selectionVisionRect(from: start, to: current, geo: geo)
        coordinator.vision.selectionRectNormalized = sel
    }

    /// Convert two view points into a Vision normalized rect (bottom-left origin).
    private func selectionVisionRect(from start: CGPoint, to end: CGPoint, geo: CGSize) -> CGRect {
        let minX = min(start.x, end.x) / max(1, geo.width)
        let maxX = max(start.x, end.x) / max(1, geo.width)
        let minYView = min(start.y, end.y) / max(1, geo.height)
        let maxYView = max(start.y, end.y) / max(1, geo.height)
        // Vision origin is bottom-left; flip Y
        let visionMinY = 1.0 - maxYView
        let visionMaxY = 1.0 - minYView
        return CGRect(
            x: minX,
            y: visionMinY,
            width: maxX - minX,
            height: visionMaxY - visionMinY
        )
    }
}
