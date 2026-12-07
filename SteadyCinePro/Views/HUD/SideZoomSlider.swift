import SwiftUI

/// Vertical side-mounted zoom slider (Blackmagic / Final Cut Camera style).
/// Shows the current zoom factor and supports tap-to-zoom markers.
struct SideZoomSlider: View {
    @Binding var zoomFactor: CGFloat
    let minZoom: CGFloat
    let maxZoom: CGFloat
    @State private var isDragging: Bool = false

    // Preset zoom stops (lens positions commonly available on iPhone)
    private let zoomStops: [CGFloat] = [1.0, 2.0, 3.0, 5.0, 10.0]

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                Spacer()

                VStack(spacing: 6) {
                    // Zoom value label
                    Text(String(format: "%.1fx", zoomFactor))
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(isDragging ? .yellow : .cyan)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.6), in: Capsule())

                    // Vertical slider track
                    ZStack(alignment: .bottom) {
                        // Track background
                        Capsule()
                            .fill(Color.white.opacity(0.12))
                            .frame(width: 6)

                        // Filled portion
                        Capsule()
                            .fill(LinearGradient(
                                colors: [.cyan, .cyan.opacity(0.6)],
                                startPoint: .bottom,
                                endPoint: .top
                            ))
                            .frame(width: 6, height: fillHeight(in: geo))

                        // Thumb
                        Circle()
                            .fill(Color.white)
                            .frame(width: 16, height: 16)
                            .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
                            .offset(y: -thumbOffset(in: geo))
                    }
                    .frame(width: 28, height: geo.size.height * 0.45)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if !isDragging {
                                    isDragging = true
                                }
                                let pct = 1.0 - max(0, min(1, value.location.y / max(1, geo.size.height * 0.45)))
                                let newZoom = minZoom + (maxZoom - minZoom) * pct
                                let snapped = snapToNearestStop(newZoom)
                                zoomFactor = snapped
                            }
                            .onEnded { _ in
                                isDragging = false
                            }
                    )

                    // Quick zoom stops
                    HStack(spacing: 3) {
                        ForEach(zoomStops.filter { $0 <= maxZoom + 0.01 }, id: \.self) { stop in
                            Button {
                                withAnimation(.easeOut(duration: 0.15)) {
                                    zoomFactor = stop
                                }
                            } label: {
                                Text(stop >= 1 ? String(format: "%.0fx", stop) : String(format: "%.1fx", stop))
                                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                                    .foregroundColor(abs(zoomFactor - stop) < 0.15 ? .black : .white)
                                    .frame(width: 22, height: 18)
                                    .background(
                                        abs(zoomFactor - stop) < 0.15
                                            ? Color.cyan
                                            : Color.white.opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 4)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.trailing, 8)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.black.opacity(0.45))
                )
                .frame(width: 56)
            }
        }
        .allowsHitTesting(true)
    }

    private func fillHeight(in geo: GeometryProxy) -> CGFloat {
        let trackHeight = geo.size.height * 0.45
        let pct = (zoomFactor - minZoom) / max(0.01, maxZoom - minZoom)
        return trackHeight * max(0, min(1, pct))
    }

    private func thumbOffset(in geo: GeometryProxy) -> CGFloat {
        let trackHeight = geo.size.height * 0.45
        let pct = (zoomFactor - minZoom) / max(0.01, maxZoom - minZoom)
        return trackHeight * max(0, min(1, pct))
    }

    private func snapToNearestStop(_ value: CGFloat) -> CGFloat {
        // Snap only when very close to a stop (within 3% of range)
        let threshold = (maxZoom - minZoom) * 0.03
        for stop in zoomStops where stop <= maxZoom + 0.01 {
            if abs(value - stop) < threshold {
                return stop
            }
        }
        return value
    }
}
