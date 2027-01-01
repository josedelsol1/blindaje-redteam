import Foundation

/// Máscara de opacidad de 8 bits: 255 = se conserva, 0 = transparente.
public struct Mask: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public var pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height)
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    public init(width: Int, height: Int, filledWith value: UInt8) {
        self.init(width: width, height: height, pixels: Array(repeating: value, count: width * height))
    }

    /// Mediana de tres fotogramas: quita el parpadeo de un solo cuadro típico de
    /// segmentar un video imagen por imagen, sin dejar estelas.
    public static func temporalMedian(_ a: Mask, _ b: Mask, _ c: Mask) -> Mask {
        guard a.pixels.count == b.pixels.count, b.pixels.count == c.pixels.count else { return b }
        var out = b
        out.pixels.withUnsafeMutableBufferPointer { dst in
            a.pixels.withUnsafeBufferPointer { pa in
                c.pixels.withUnsafeBufferPointer { pc in
                    for i in 0..<dst.count {
                        let x = pa[i], y = dst[i], z = pc[i]
                        dst[i] = max(min(x, y), min(max(x, y), z))
                    }
                }
            }
        }
        return out
    }

    public static func stabilized(_ masks: [Mask]) -> [Mask] {
        guard masks.count > 2 else { return masks }
        return masks.indices.map { i in
            guard i > 0, i < masks.count - 1 else { return masks[i] }
            return temporalMedian(masks[i - 1], masks[i], masks[i + 1])
        }
    }

    /// Recorta el borde hacia adentro para eliminar halos del fondo, dejándolo suave.
    public func shrunk(by radius: Int) -> Mask {
        guard radius > 0 else { return self }
        let blurred = boxBlurred(radius: radius)
        var out = self
        for i in out.pixels.indices {
            // El borde original queda en ~0.5 tras el desenfoque; se parte desde ahí.
            let value = (Int(blurred.pixels[i]) - 128) * 255 / 127
            out.pixels[i] = min(pixels[i], UInt8(clamping: value))
        }
        return out
    }

    func boxBlurred(radius: Int) -> Mask {
        var horizontal = pixels
        Self.blurLines(from: pixels, into: &horizontal, lines: height, length: width, lineStride: width, step: 1, radius: radius)
        var vertical = horizontal
        Self.blurLines(from: horizontal, into: &vertical, lines: width, length: height, lineStride: 1, step: width, radius: radius)
        return Mask(width: width, height: height, pixels: vertical)
    }

    private static func blurLines(
        from source: [UInt8], into target: inout [UInt8],
        lines: Int, length: Int, lineStride: Int, step: Int, radius: Int
    ) {
        guard length > 0 else { return }
        let window = 2 * radius + 1
        source.withUnsafeBufferPointer { src in
            target.withUnsafeMutableBufferPointer { dst in
                for line in 0..<lines {
                    let base = line * lineStride
                    var sum = 0
                    for k in -radius...radius {
                        sum += Int(src[base + min(max(k, 0), length - 1) * step])
                    }
                    for i in 0..<length {
                        dst[base + i * step] = UInt8(sum / window)
                        let leaving = min(max(i - radius, 0), length - 1)
                        let entering = min(i + radius + 1, length - 1)
                        sum += Int(src[base + entering * step]) - Int(src[base + leaving * step])
                    }
                }
            }
        }
    }
}

/// Eliminación de fondo por color.
public enum ChromaKey {
    /// - Parameter rgba: píxeles RGBA de 8 bits, filas contiguas.
    public static func mask(rgba: UnsafeBufferPointer<UInt8>, width: Int, height: Int, key: RGBAColor, tolerance: Double) -> Mask {
        precondition(rgba.count >= width * height * 4)
        let (keyCb, keyCr) = chroma(key.red, key.green, key.blue)
        let keyLuma = luma(key.red, key.green, key.blue)
        // Blanco, negro y grises no tienen croma: ahí manda el brillo.
        let isNeutral = (keyCb * keyCb + keyCr * keyCr).squareRoot() < 0.08
        let inner = tolerance * 0.5
        let softness = 0.08

        var mask = Mask(width: width, height: height, filledWith: 255)
        mask.pixels.withUnsafeMutableBufferPointer { out in
            for i in 0..<(width * height) {
                let r = Double(rgba[i * 4]) / 255
                let g = Double(rgba[i * 4 + 1]) / 255
                let b = Double(rgba[i * 4 + 2]) / 255
                let (cb, cr) = chroma(r, g, b)
                var distance = ((cb - keyCb) * (cb - keyCb) + (cr - keyCr) * (cr - keyCr)).squareRoot()
                if isNeutral { distance = max(distance, abs(luma(r, g, b) - keyLuma)) }
                let opacity = min(max((distance - inner) / softness, 0), 1)
                out[i] = UInt8((opacity * 255).rounded())
            }
        }
        return mask
    }

    /// Adivina el color del fondo mirando las cuatro esquinas.
    public static func dominantCornerColor(rgba: UnsafeBufferPointer<UInt8>, width: Int, height: Int) -> RGBAColor {
        let side = max(1, min(width, height) / 16)
        var samples: [[Double]] = []
        for (x0, y0) in [(0, 0), (width - side, 0), (0, height - side), (width - side, height - side)] {
            var sum = [0.0, 0.0, 0.0]
            for y in y0..<(y0 + side) {
                for x in x0..<(x0 + side) {
                    for c in 0..<3 { sum[c] += Double(rgba[(y * width + x) * 4 + c]) }
                }
            }
            samples.append(sum.map { $0 / Double(side * side) / 255 })
        }
        // Mediana por canal: ignora una esquina tapada por el sujeto.
        let channel = { (c: Int) -> Double in
            let sorted = samples.map { $0[c] }.sorted()
            return (sorted[1] + sorted[2]) / 2
        }
        return RGBAColor(channel(0), channel(1), channel(2))
    }

    private static func luma(_ r: Double, _ g: Double, _ b: Double) -> Double {
        0.299 * r + 0.587 * g + 0.114 * b
    }

    private static func chroma(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double) {
        let y = luma(r, g, b)
        return ((b - y) * 0.564, (r - y) * 0.713)
    }
}
