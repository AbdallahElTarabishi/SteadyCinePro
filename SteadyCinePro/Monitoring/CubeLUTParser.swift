import Foundation
import CoreImage

struct CubeLUT: Identifiable {
    let id: String
    let name: String
    let dimension: Int
    let data: Data
}

enum CubeLUTParser {
    static func parse(url: URL) throws -> CubeLUT {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        let content = try String(contentsOf: url, encoding: .utf8)
        var size = 0
        var values: [Float] = []

        for rawLine in content.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("TITLE") || line.hasPrefix("DOMAIN_") {
                continue
            }
            if line.hasPrefix("LUT_3D_SIZE") {
                let parts = line.split(separator: " ")
                if parts.count >= 2, let parsed = Int(parts[1]) {
                    size = parsed
                    values.reserveCapacity(parsed * parsed * parsed * 4)
                }
                continue
            }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if parts.count >= 3,
               let r = Float(parts[0]),
               let g = Float(parts[1]),
               let b = Float(parts[2]) {
                values.append(r)
                values.append(g)
                values.append(b)
                values.append(1.0)
            }
        }

        guard size > 1, values.count == size * size * size * 4 else {
            throw NSError(
                domain: "CubeLUTParser",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Invalid .cube 3D LUT file (expected \(size * size * size) RGB entries)."]
            )
        }

        let data = values.withUnsafeBytes { Data($0) }
        return CubeLUT(
            id: url.lastPathComponent,
            name: url.deletingPathExtension().lastPathComponent,
            dimension: size,
            data: data
        )
    }

    static func builtInLUTs() -> [CubeLUT] {
        [
            generateProceduralLUT(name: "Rec.709 Cinema", dimension: 17) { r, g, b in
                let contrast = { (v: Float) -> Float in
                    let x = (v - 0.5) * 1.16 + 0.5
                    return max(0, min(1, x))
                }
                return (contrast(r), contrast(g), contrast(b))
            },
            generateProceduralLUT(name: "Teal & Orange", dimension: 17) { r, g, b in
                let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
                let shadowWeight = max(0, 1.0 - luma * 1.8)
                let highlightWeight = max(0, (luma - 0.35) * 1.4)
                let nr = max(0, min(1, r + highlightWeight * 0.12 - shadowWeight * 0.07))
                let ng = max(0, min(1, g + shadowWeight * 0.03 + highlightWeight * 0.02))
                let nb = max(0, min(1, b + shadowWeight * 0.14 - highlightWeight * 0.10))
                return (nr, ng, nb)
            },
            generateProceduralLUT(name: "Kodak 2383", dimension: 17) { r, g, b in
                func sCurve(_ x: Float) -> Float {
                    let t = max(0, min(1, x))
                    return t * t * (3.0 - 2.0 * t)
                }
                let nr = min(1, sCurve(r) * 1.03)
                let ng = sCurve(g) * 0.99
                let nb = max(0, sCurve(b) * 0.94 + 0.02)
                return (nr, ng, nb)
            },
            generateProceduralLUT(name: "Monochrome Noir", dimension: 17) { r, g, b in
                let y = 0.299 * r + 0.587 * g + 0.114 * b
                let c = max(0, min(1, (y - 0.5) * 1.28 + 0.5))
                return (c, c, c)
            }
        ]
    }

    static func generateFalseColorLUT(dimension: Int = 17) -> CubeLUT {
        generateProceduralLUT(name: "False Color IRE", dimension: dimension) { r, g, b in
            let ire = 0.2126 * r + 0.7152 * g + 0.0722 * b
            switch ire {
            case ..<0.08:
                return (0.45, 0.0, 0.75) // Deep shadow / crushed black (Purple)
            case 0.08..<0.22:
                return (0.0, 0.35, 0.95) // Shadows (Blue)
            case 0.22..<0.42:
                return (0.28, 0.28, 0.28) // Mid-low grey
            case 0.42..<0.54:
                return (0.15, 0.85, 0.25) // Middle Grey 18% (Green)
            case 0.54..<0.68:
                return (0.95, 0.55, 0.75) // Skin tones (Pink)
            case 0.68..<0.85:
                return (0.65, 0.65, 0.65) // High mids
            case 0.85..<0.95:
                return (0.98, 0.88, 0.10) // Near clipping (Yellow)
            default:
                return (1.0, 0.08, 0.08)  // Clipping (Red)
            }
        }
    }

    private static func generateProceduralLUT(
        name: String,
        dimension: Int,
        transform: (Float, Float, Float) -> (Float, Float, Float)
    ) -> CubeLUT {
        var buffer: [Float] = []
        buffer.reserveCapacity(dimension * dimension * dimension * 4)
        let denom = Float(dimension - 1)

        // Apple CIColorCube orders B slowest, then G, then R fastest
        for bIndex in 0..<dimension {
            let b = Float(bIndex) / denom
            for gIndex in 0..<dimension {
                let g = Float(gIndex) / denom
                for rIndex in 0..<dimension {
                    let r = Float(rIndex) / denom
                    let (nr, ng, nb) = transform(r, g, b)
                    buffer.append(nr)
                    buffer.append(ng)
                    buffer.append(nb)
                    buffer.append(1.0)
                }
            }
        }

        let data = buffer.withUnsafeBytes { Data($0) }
        return CubeLUT(id: name, name: name, dimension: dimension, data: data)
    }
}
