import Foundation
import libwebp

public enum WebPError: LocalizedError, Equatable {
    case encodingFailed(String)
    case invalidFile
    case notAnimated
    case tooLarge(bytes: Int)

    public var errorDescription: String? {
        switch self {
        case .encodingFailed(let detail):
            return "No se pudo crear el sticker. \(detail)"
        case .invalidFile:
            return "El archivo no es un WebP válido."
        case .notAnimated:
            return "El sticker no tiene movimiento. Agrega una animación al texto o a la imagen."
        case .tooLarge(let bytes):
            return "El sticker pesa \(bytes / 1024) KB y WhatsApp acepta hasta 500 KB. Acorta el clip o quita el fondo."
        }
    }
}

public struct WebPInfo: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let frameDurationsMS: [Int]
    public let byteCount: Int

    public var durationMS: Int { frameDurationsMS.reduce(0, +) }

    /// Lee la cabecera y los tiempos de un WebP.
    public init(data: Data) throws {
        var durations: [Int] = []
        var size = (0, 0)
        let isValid = data.withUnsafeBytes { raw -> Bool in
            var webp = WebPData(bytes: raw.bindMemory(to: UInt8.self).baseAddress, size: raw.count)
            guard let demuxer = WebPDemux(&webp) else { return false }
            defer { WebPDemuxDelete(demuxer) }
            size = (Int(WebPDemuxGetI(demuxer, WEBP_FF_CANVAS_WIDTH)), Int(WebPDemuxGetI(demuxer, WEBP_FF_CANVAS_HEIGHT)))

            var iterator = WebPIterator()
            guard WebPDemuxGetFrame(demuxer, 1, &iterator) != 0 else { return false }
            defer { WebPDemuxReleaseIterator(&iterator) }
            repeat { durations.append(Int(iterator.duration)) } while WebPDemuxNextFrame(&iterator) != 0
            return true
        }
        guard isValid else { throw WebPError.invalidFile }
        width = size.0
        height = size.1
        frameDurationsMS = durations
        byteCount = data.count
    }

    /// Las mismas comprobaciones que hace WhatsApp al importar.
    public func validateForWhatsApp() throws {
        guard frameDurationsMS.count > 1 else { throw WebPError.notAnimated }
        guard byteCount <= WhatsAppLimits.maxAnimatedBytes else { throw WebPError.tooLarge(bytes: byteCount) }
        guard width == WhatsAppLimits.canvasSize, height == WhatsAppLimits.canvasSize else {
            throw WebPError.encodingFailed("Debe medir 512×512 y mide \(width)×\(height).")
        }
        guard frameDurationsMS.allSatisfy({ $0 >= WhatsAppLimits.minFrameDurationMS }), durationMS <= WhatsAppLimits.maxDurationMS else {
            throw WebPError.encodingFailed("La duración está fuera de lo que acepta WhatsApp.")
        }
    }
}

public enum AnimatedWebP {
    public struct Result: Sendable {
        public let data: Data
        public let quality: Float
        /// 1 = todos los fotogramas, 2 = uno de cada dos...
        public let frameStep: Int
    }

    public static func encode(frames: FrameStore, frameDurationMS: Int, quality: Float, frameStep: Int = 1) throws -> Data {
        var options = WebPAnimEncoderOptions()
        guard WebPAnimEncoderOptionsInit(&options) != 0,
              let encoder = WebPAnimEncoderNew(Int32(frames.width), Int32(frames.height), &options)
        else { throw WebPError.encodingFailed("No se pudo iniciar el codificador.") }
        defer { WebPAnimEncoderDelete(encoder) }

        var config = WebPConfig()
        guard WebPConfigInit(&config) != 0 else { throw WebPError.encodingFailed("Configuración no válida.") }
        config.quality = quality
        config.alpha_quality = 80
        config.method = 3
        config.thread_level = 1

        var timestamp = 0
        for index in stride(from: 0, to: frames.count, by: frameStep) {
            try Task.checkCancellation()
            var picture = WebPPicture()
            guard WebPPictureInit(&picture) != 0 else { throw WebPError.encodingFailed("Imagen no válida.") }
            defer { WebPPictureFree(&picture) }
            picture.width = Int32(frames.width)
            picture.height = Int32(frames.height)
            picture.use_argb = 1
            let imported = try frames.withFrame(index) { WebPPictureImportRGBA(&picture, $0, Int32(frames.width * 4)) }
            guard imported != 0, WebPAnimEncoderAdd(encoder, &picture, Int32(timestamp), &config) != 0 else {
                throw WebPError.encodingFailed(String(cString: WebPAnimEncoderGetError(encoder)))
            }
            timestamp += min(frameStep, frames.count - index) * frameDurationMS
        }

        var output = WebPData()
        WebPDataInit(&output)
        defer { WebPDataClear(&output) }
        guard WebPAnimEncoderAdd(encoder, nil, Int32(timestamp), nil) != 0,
              WebPAnimEncoderAssemble(encoder, &output) != 0,
              let bytes = output.bytes
        else { throw WebPError.encodingFailed(String(cString: WebPAnimEncoderGetError(encoder))) }
        return Data(bytes: bytes, count: output.size)
    }

    /// Busca la mejor calidad que quepa en `maxBytes`. Si ni la calidad mínima
    /// aceptable cabe, reduce los fotogramas a la mitad y vuelve a intentar.
    public static func encodeFitting(
        frames: FrameStore, frameDurationMS: Int,
        maxBytes: Int = WhatsAppLimits.maxAnimatedBytes,
        onAttempt: (Int) -> Void = { _ in }
    ) throws -> Result {
        let best: Float = 80
        let acceptable: Float = 25
        var attempt = 0
        func run(_ quality: Float, _ step: Int) throws -> Data {
            attempt += 1
            onAttempt(attempt)
            return try encode(frames: frames, frameDurationMS: frameDurationMS, quality: quality, frameStep: step)
        }

        var smallest = Int.max
        var step = 1
        while true {
            let high = try run(best, step)
            if high.count <= maxBytes { return Result(data: high, quality: best, frameStep: step) }

            let low = try run(acceptable, step)
            smallest = min(smallest, low.count)
            if low.count <= maxBytes {
                var result = Result(data: low, quality: acceptable, frameStep: step)
                var bounds = (low: acceptable, high: best)
                for _ in 0..<3 {
                    let middle = ((bounds.low + bounds.high) / 2).rounded()
                    let data = try run(middle, step)
                    if data.count <= maxBytes {
                        result = Result(data: data, quality: middle, frameStep: step)
                        bounds.low = middle
                    } else {
                        bounds.high = middle
                    }
                }
                return result
            }

            // Por debajo de ~4 fotogramas por segundo ya no parece animación.
            let next = step * 2
            guard frameDurationMS * next <= 250, frames.count / next >= 2 else { break }
            step = next
        }

        let last = try run(5, step)
        guard last.count <= maxBytes else { throw WebPError.tooLarge(bytes: min(smallest, last.count)) }
        return Result(data: last, quality: 5, frameStep: step)
    }
}
