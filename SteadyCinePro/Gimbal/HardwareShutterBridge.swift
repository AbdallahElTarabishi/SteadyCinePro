import SwiftUI
import AVKit

/// Captures iOS 17.2+ hardware camera/Bluetooth HID shutter events
/// (supports Hohem iSteady X3 SE handle & magnetic remote shutter button).
struct HardwareShutterModifier: ViewModifier {
    let onShutterTrigger: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 17.2, *) {
            content.onCameraCaptureEvent { event in
                if event.phase == .ended {
                    onShutterTrigger()
                }
            }
        } else {
            content
        }
    }
}

extension View {
    func onHardwareShutter(_ action: @escaping () -> Void) -> some View {
        modifier(HardwareShutterModifier(onShutterTrigger: action))
    }
}
