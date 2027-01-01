import AVFoundation
import ImageIO
import StickerCore
import UniformTypeIdentifiers

enum MediaError: LocalizedError {
    case unreadable
    case noFrames

    var errorDescription: String? {
        switch self {
        case .unreadable: return "No se pudo abrir ese archivo. Prueba con un video, un GIF o una foto."
        case .noFrames: return "No se pudieron leer los fotogramas del video."
        }
    }
}

/// El original que se está convirtiendo en sticker.
struct MediaSource: @unchecked Sendable {
    enum Content {
        case video(AVAsset)
        case animated(images: [CGImage], startTimes: [Double])
        case photo(CGImage)
        case none
    }

    let url: URL?
    let content: Content
    let duration: Double

    /// Más que el lienzo de 512 para poder acercar un poco sin perder nitidez.
    static let maxSide = 640

    static let empty = MediaSource(url: nil, content: .none, duration: 0)

    var kind: MediaKind {
        switch content {
        case .video: return .video
        case .animated: return .animatedImage
        case .photo: return .photo
        case .none: return .none
        }
    }

    static func load(url: URL) async throws -> MediaSource {
        let type = UTType(filenameExtension: url.pathExtension)
        if type?.conforms(to: .image) == true {
            return try loadImage(url: url)
        }
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration).seconds, duration.isFinite, duration > 0,
              let tracks = try? await asset.loadTracks(withMediaType: .video), !tracks.isEmpty
        else { throw MediaError.unreadable }
        return MediaSource(url: url, content: .video(asset), duration: duration)
    }

    private static func loadImage(url: URL) throws -> MediaSource {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw MediaError.unreadable }
        let count = CGImageSourceGetCount(source)
        // HEIC puede traer varias imágenes que no son una animación: solo cuenta si hay tiempos.
        let delays = (0..<count).map { frameDelay(source, index: $0) }
        guard count > 1, delays.contains(where: { $0 != nil }) else {
            guard let image = thumbnail(source, index: CGImageSourceGetPrimaryImageIndex(source), maxSide: 1024) else {
                throw MediaError.unreadable
            }
            return MediaSource(url: url, content: .photo(image), duration: 0)
        }

        var images: [CGImage] = []
        var startTimes: [Double] = []
        var time = 0.0
        // Un GIF más largo que esto ya no cabe en un sticker de 10 s a velocidad ×3.
        for index in 0..<count where time < 30 && images.count < 400 {
            guard let image = thumbnail(source, index: index, maxSide: 480) else { continue }
            images.append(image)
            startTimes.append(time)
            time += delays[index] ?? 0.1
        }
        guard !images.isEmpty else { throw MediaError.unreadable }
        return MediaSource(url: url, content: .animated(images: images, startTimes: startTimes), duration: time)
    }

    private static func thumbnail(_ source: CGImageSource, index: Int, maxSide: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, index, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
        ] as CFDictionary)
    }

    private static func frameDelay(_ source: CGImageSource, index: Int) -> Double? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else { return nil }
        let formats: [(CFString, CFString, CFString)] = [
            (kCGImagePropertyGIFDictionary, kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFDelayTime),
            (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPUnclampedDelayTime, kCGImagePropertyWebPDelayTime),
            (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGUnclampedDelayTime, kCGImagePropertyAPNGDelayTime),
        ]
        for (dictionary, unclamped, clamped) in formats {
            guard let values = properties[dictionary] as? [CFString: Any] else { continue }
            guard let delay = (values[unclamped] as? Double) ?? (values[clamped] as? Double) else { continue }
            // Igual que los navegadores: los retardos casi nulos valen 100 ms.
            return delay < 0.011 ? 0.1 : delay
        }
        return nil
    }

    /// Entrega los fotogramas pedidos, en orden. Si uno falla, repite el anterior.
    func forEachFrame(at times: [Double], maxSide: Int = Self.maxSide, _ body: (Int, CGImage) async throws -> Void) async throws {
        switch content {
        case .none:
            return
        case .photo(let image):
            for index in times.indices { try await body(index, image) }
        case .animated(let images, let startTimes):
            for (index, time) in times.enumerated() {
                let frame = startTimes.lastIndex { $0 <= time + 0.001 } ?? 0
                try await body(index, images[frame])
            }
        case .video(let asset):
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: maxSide, height: maxSide)
            generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 30)
            generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 30)

            var last: CGImage?
            var pending: [Int] = []
            for (index, time) in times.enumerated() {
                try Task.checkCancellation()
                let safeTime = min(time, max(duration - 0.05, 0))
                if let image = try? await generator.image(at: CMTime(seconds: safeTime, preferredTimescale: 600)).image {
                    for skipped in pending { try await body(skipped, image) }
                    pending = []
                    last = image
                    try await body(index, image)
                } else if let last {
                    try await body(index, last)
                } else {
                    pending.append(index)
                }
            }
            try Task.checkCancellation()
            if last == nil { throw MediaError.noFrames }
        }
    }
}
