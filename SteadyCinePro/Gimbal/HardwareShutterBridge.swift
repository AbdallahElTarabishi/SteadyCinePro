import SwiftUI
import AVKit

/// Captures hardware camera / Bluetooth HID shutter events
/// (supports Hohem iSteady X3 SE handle & magnetic remote shutter button).
struct HardwareShutterModifier: ViewModifier {
    let onShutterTrigger: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onCameraCaptureEvent { event in
                if event.phase == .ended {
                    onShutterTrigger()
                }
            }
        } else {
            content.background(
                LegacyCaptureEventOverlay(onShutterTrigger: onShutterTrigger)
                    .allowsHitTesting(false)
            )
        }
    }
}

private struct LegacyCaptureEventOverlay: UIViewControllerRepresentable {
    let onShutterTrigger: () -> Void

    func makeUIViewController(context: Context) -> Controller {
        let vc = Controller()
        vc.onShutterTrigger = onShutterTrigger
        return vc
    }

    func updateUIViewController(_ uiViewController: Controller, context: Context) {
        uiViewController.onShutterTrigger = onShutterTrigger
    }

    final class Controller: UIViewController {
        var onShutterTrigger: (() -> Void)?

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
            if #available(iOS 17.2, *) {
                let interaction = AVCaptureEventInteraction { [weak self] event in
                    if event.phase == .ended {
                        self?.onShutterTrigger?()
                    }
                }
                view.addInteraction(interaction)
            }
        }
    }
}

extension View {
    func onHardwareShutter(_ action: @escaping () -> Void) -> some View {
        modifier(HardwareShutterModifier(onShutterTrigger: action))
    }
}
