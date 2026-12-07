import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Metal
import Combine
import AVFoundation

@MainActor
final class MonitoringPipeline: ObservableObject {
    @Published var availableLUTs: [CubeLUT] = CubeLUTParser.builtInLUTs()
    @Published var histogramBins: [Float] = Array(repeating: 0, count: 48)

    nonisolated(unsafe) let mtlDevice: MTLDevice?
    nonisolated(unsafe) let ciContext: CIContext

    private nonisolated(unsafe) var falseColorLUT: CubeLUT = CubeLUTParser.generateFalseColorLUT()
    private nonisolated(unsafe) var cachedLUTs: [CubeLUT] = CubeLUTParser.builtInLUTs()
    private nonisolated(unsafe) var frameCounter = 0

    // Latest processed image rendered by MetalPreviewView
    nonisolated(unsafe) var latestCIImage: CIImage?
    nonisolated(unsafe) var onFrameRendered: (() -> Void)?

    init() {
        let device = MTLCreateSystemDefaultDevice()
        self.mtlDevice = device
        if let device {
            self.ciContext = CIContext(mtlDevice: device, options: [
                .cacheIntermediates: false,
                .priorityRequestLow: false
            ])
        } else {
            self.ciContext = CIContext()
        }
        self.cachedLUTs = availableLUTs
    }

    func importCubeLUT(from url: URL) throws {
        let lut = try CubeLUTParser.parse(url: url)
        if let existingIdx = availableLUTs.firstIndex(where: { $0.name == lut.name }) {
            availableLUTs[existingIdx] = lut
        } else {
            availableLUTs.append(lut)
        }
        cachedLUTs = availableLUTs
    }

    nonisolated func process(sampleBuffer: CMSampleBuffer, state: MonitoringToolsState) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        var image = CIImage(cvPixelBuffer: pixelBuffer)

        // 1. LUT Preview
        if state.lutPreviewEnabled,
           let lut = cachedLUTs.first(where: { $0.name == state.selectedLUTName }) {
            let filter = CIFilter.colorCubeWithColorSpace()
            filter.inputImage = image
            filter.cubeDimension = Float(lut.dimension)
            filter.cubeData = lut.data
            filter.colorSpace = CGColorSpaceCreateDeviceRGB()
            if let out = filter.outputImage {
                image = out
            }
        }

        // 2. Live Histogram (every 4th frame to keep GPU budget minimal)
        frameCounter += 1
        if state.histogramEnabled && frameCounter % 4 == 0 {
            computeHistogram(from: image)
        }

        // 3. False Color (Blackmagic IRE exposure map)
        if state.falseColorEnabled {
            let fcFilter = CIFilter.colorCubeWithColorSpace()
            fcFilter.inputImage = image
            fcFilter.cubeDimension = Float(falseColorLUT.dimension)
            fcFilter.cubeData = falseColorLUT.data
            fcFilter.colorSpace = CGColorSpaceCreateDeviceRGB()
            if let out = fcFilter.outputImage {
                image = out
            }
        } else {
            // 4. Focus Peaking (Green sharp edge highlight)
            if state.focusPeakingEnabled {
                image = applyFocusPeaking(to: image)
            }

            // 5. Zebra Stripes (Overexposure warning)
            if state.zebraEnabled {
                image = applyZebra(to: image, threshold: state.zebraThreshold)
            }
        }

        latestCIImage = image
        onFrameRendered?()
    }

    nonisolated private func applyFocusPeaking(to input: CIImage) -> CIImage {
        let edges = CIFilter.edges()
        edges.inputImage = input
        edges.intensity = 6.5
        guard let edgeImage = edges.outputImage else { return input }

        let tint = CIFilter.colorMatrix()
        tint.inputImage = edgeImage
        tint.rVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        tint.gVector = CIVector(x: 0.4, y: 1.0, z: 0.2, w: 0)
        tint.bVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        tint.aVector = CIVector(x: 0.35, y: 0.35, z: 0.35, w: 0)

        guard let greenEdges = tint.outputImage else { return input }
        let comp = CIFilter.additionCompositing()
        comp.inputImage = greenEdges
        comp.backgroundImage = input
        return comp.outputImage ?? input
    }

    nonisolated private func applyZebra(to input: CIImage, threshold: Float) -> CIImage {
        // Compute luma and threshold highlights
        let lumaMatrix = CIFilter.colorMatrix()
        lumaMatrix.inputImage = input
        let scale: CGFloat = 12.0
        let bias = CGFloat(-threshold) * scale
        lumaMatrix.rVector = CIVector(x: 0.2126 * scale, y: 0.7152 * scale, z: 0.0722 * scale, w: 0)
        lumaMatrix.gVector = CIVector(x: 0.2126 * scale, y: 0.7152 * scale, z: 0.0722 * scale, w: 0)
        lumaMatrix.bVector = CIVector(x: 0.2126 * scale, y: 0.7152 * scale, z: 0.0722 * scale, w: 0)
        lumaMatrix.biasVector = CIVector(x: bias, y: bias, z: bias, w: 0)

        guard let mask = lumaMatrix.outputImage?.clampedToExtent() else { return input }

        let stripes = CIFilter.stripesGenerator()
        stripes.center = CGPoint(x: 0, y: 0)
        stripes.color0 = CIColor(red: 1, green: 0.2, blue: 0.1, alpha: 0.75)
        stripes.color1 = CIColor(red: 1, green: 1, blue: 1, alpha: 0.1)
        stripes.width = 6

        guard let stripeImg = stripes.outputImage?
            .transformed(by: CGAffineTransform(rotationAngle: .pi / 4))
            .cropped(to: input.extent) else {
            return input
        }

        let blend = CIFilter.blendWithMask()
        blend.inputImage = stripeImg
        blend.backgroundImage = input
        blend.maskImage = mask
        return blend.outputImage ?? input
    }

    nonisolated private func computeHistogram(from image: CIImage) {
        let histFilter = CIFilter.areaHistogram()
        histFilter.inputImage = image
        histFilter.extent = image.extent
        histFilter.count = 48
        histFilter.scale = 1.0

        guard let histOutput = histFilter.outputImage else { return }
        var bitmap = [UInt8](repeating: 0, count: 48 * 4)
        ciContext.render(
            histOutput,
            toBitmap: &bitmap,
            rowBytes: 48 * 4,
            bounds: CGRect(x: 0, y: 0, width: 48, height: 1),
            format: .RGBA8,
            colorSpace: nil
        )

        var bins: [Float] = []
        bins.reserveCapacity(48)
        for i in 0..<48 {
            let r = Float(bitmap[i * 4]) / 255.0
            let g = Float(bitmap[i * 4 + 1]) / 255.0
            let b = Float(bitmap[i * 4 + 2]) / 255.0
            bins.append((r + g + b) / 3.0)
        }
        let maxVal = max(0.01, bins.max() ?? 1.0)
        let normalized = bins.map { min(1.0, $0 / maxVal) }
        Task { @MainActor in
            self.histogramBins = normalized
        }
    }
}
