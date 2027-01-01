import CoreGraphics
import CoreVideo
import StickerCore

/// Conversiones entre imágenes de Core Graphics y los tipos del núcleo.
enum ImageTools {
    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    static func makeContext(width: Int, height: Int) -> CGContext? {
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    }

    /// Ejecuta `body` con los píxeles RGBA de la imagen.
    static func withRGBA<T>(_ image: CGImage, _ body: (UnsafeBufferPointer<UInt8>) -> T) -> T? {
        guard let context = makeContext(width: image.width, height: image.height) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let data = context.data else { return nil }
        let count = image.width * image.height * 4
        return body(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: count))
    }

    static func image(from mask: Mask) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(mask.pixels) as CFData) else { return nil }
        return CGImage(
            width: mask.width, height: mask.height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: mask.width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }

    /// Dibuja sobre la máscara en coordenadas con el origen arriba a la izquierda.
    static func drawing(on mask: Mask, _ body: (CGContext) -> Void) -> Mask {
        var result = mask
        result.pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: mask.width, height: mask.height, bitsPerComponent: 8,
                bytesPerRow: mask.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return }
            context.translateBy(x: 0, y: CGFloat(mask.height))
            context.scaleBy(x: 1, y: -1)
            body(context)
        }
        return result
    }

    static func resized(_ mask: Mask, width: Int, height: Int) -> Mask? {
        if mask.width == width, mask.height == height { return mask }
        guard let image = image(from: mask) else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height)
        let isDrawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return isDrawn ? Mask(width: width, height: height, pixels: pixels) : nil
    }

    /// Vision entrega máscaras en coma flotante o en 8 bits según la petición.
    static func mask(from buffer: CVPixelBuffer) -> Mask? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let format = CVPixelBufferGetPixelFormatType(buffer)
        var mask = Mask(width: width, height: height, filledWith: 0)

        for y in 0..<height {
            let row = base + y * bytesPerRow
            switch format {
            case kCVPixelFormatType_OneComponent32Float:
                let values = row.assumingMemoryBound(to: Float32.self)
                for x in 0..<width { mask.pixels[y * width + x] = UInt8(min(max(values[x], 0), 1) * 255) }
            case kCVPixelFormatType_OneComponent8:
                let values = row.assumingMemoryBound(to: UInt8.self)
                for x in 0..<width { mask.pixels[y * width + x] = values[x] }
            default:
                return nil
            }
        }
        return mask
    }

    static func applying(_ mask: Mask, to image: CGImage) -> CGImage? {
        guard let context = makeContext(width: image.width, height: image.height),
              let maskImage = Self.image(from: mask)
        else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.clip(to: bounds, mask: maskImage)
        context.draw(image, in: bounds)
        return context.makeImage()
    }
}
