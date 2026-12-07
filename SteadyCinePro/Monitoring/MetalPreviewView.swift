import SwiftUI
import MetalKit
import CoreImage

struct MetalPreviewView: UIViewRepresentable {
    let pipeline: MonitoringPipeline

    func makeCoordinator() -> Coordinator {
        Coordinator(pipeline: pipeline)
    }

    func makeUIView(context: Context) -> MTKView {
        let mtkView = MTKView()
        mtkView.device = pipeline.mtlDevice
        mtkView.framebufferOnly = false
        mtkView.isPaused = true
        mtkView.enableSetNeedsDisplay = true
        mtkView.contentMode = .scaleAspectFit
        mtkView.backgroundColor = .black
        mtkView.delegate = context.coordinator

        pipeline.onFrameRendered = { [weak mtkView] in
            DispatchQueue.main.async {
                mtkView?.setNeedsDisplay()
            }
        }
        return mtkView
    }

    func updateUIView(_ uiView: MTKView, context: Context) {}

    final class Coordinator: NSObject, MTKViewDelegate {
        private let pipeline: MonitoringPipeline
        private let commandQueue: MTLCommandQueue?

        init(pipeline: MonitoringPipeline) {
            self.pipeline = pipeline
            self.commandQueue = pipeline.mtlDevice?.makeCommandQueue()
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let drawable = view.currentDrawable,
                  let commandBuffer = commandQueue?.makeCommandBuffer(),
                  let image = pipeline.latestCIImage else {
                return
            }

            let drawableSize = view.drawableSize
            guard drawableSize.width > 0, drawableSize.height > 0 else { return }

            let scaleX = drawableSize.width / image.extent.width
            let scaleY = drawableSize.height / image.extent.height
            let scale = min(scaleX, scaleY)

            let scaled = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let xOffset = (drawableSize.width - scaled.extent.width) / 2.0 - scaled.extent.origin.x
            let yOffset = (drawableSize.height - scaled.extent.height) / 2.0 - scaled.extent.origin.y
            let centered = scaled.transformed(by: CGAffineTransform(translationX: xOffset, y: yOffset))

            let destination = CIRenderDestination(
                width: Int(drawableSize.width),
                height: Int(drawableSize.height),
                pixelFormat: view.colorPixelFormat,
                commandBuffer: commandBuffer,
                mtlTextureProvider: { drawable.texture }
            )

            _ = try? pipeline.ciContext.startTask(toRender: centered, to: destination)
            commandBuffer.present(drawable)
            commandBuffer.commit()
        }
    }
}
