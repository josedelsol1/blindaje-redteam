import CoreGraphics
import StickerCore
import Vision

struct ProcessedClip: @unchecked Sendable {
    var plan: FramePlan
    /// Fotogramas ya recortados, en el orden de `plan.sourceTimes`. Vacío si no hay imagen.
    var frames: [CGImage]
    /// El recorte automático no encontró a nadie en ningún fotograma.
    var subjectNotFound = false

    func image(at position: Int) -> CGImage? {
        let index = plan.order[position]
        return frames.indices.contains(index) ? frames[index] : nil
    }
}

/// Lo que obliga a volver a procesar el video. Mover un texto, por ejemplo, no.
struct ProcessingKey: Hashable {
    let clip: ClipSettings
    let background: BackgroundSettings
    let strokes: [BrushStroke]

    init(_ document: StickerDocument) {
        clip = document.clip
        background = document.background
        strokes = document.strokes
    }
}

/// Extrae fotogramas y les quita el fondo. Guarda los pasos intermedios para que
/// un trazo de borrador no obligue a segmentar todo otra vez.
actor ClipPipeline {
    private let source: MediaSource
    private var frames: [Int: CGImage] = [:]
    /// `nil` guardado = Vision no encontró sujeto en ese fotograma.
    private var masks: [Int: Mask?] = [:]
    private var maskSettings: BackgroundSettings?

    init(source: MediaSource) {
        self.source = source
    }

    func process(_ document: StickerDocument, progress: @Sendable (Double) -> Void) async throws -> ProcessedClip {
        let plan = FramePlan(mediaKind: source.kind, clip: document.clip, sourceDuration: source.duration)
        guard source.kind != .none else { return ProcessedClip(plan: plan, frames: []) }

        let keys = plan.sourceTimes.map { Int(($0 * 1000).rounded()) }
        let needsMasks = document.background.mode != .keep
        try await extractFrames(plan: plan, keys: keys) { progress($0 * (needsMasks ? 0.3 : 1)) }

        var found: [Mask?] = Array(repeating: nil, count: keys.count)
        if needsMasks {
            found = try segment(keys: keys, settings: document.background) { progress(0.3 + $0 * 0.7) }
        }

        var result = ProcessedClip(plan: plan, frames: [])
        result.subjectNotFound = needsMasks && found.allSatisfy { $0 == nil }
        let isUntouched = (!needsMasks || result.subjectNotFound) && document.strokes.isEmpty
        let base = isUntouched || result.subjectNotFound ? found : Mask.fillingGaps(found)

        for (index, key) in keys.enumerated() {
            try Task.checkCancellation()
            guard let frame = frames[key] else { throw MediaError.noFrames }
            if isUntouched {
                result.frames.append(frame)
                continue
            }
            var mask = base[index]?.shrunk(by: document.background.edgeShrink)
                ?? Mask(width: frame.width, height: frame.height, filledWith: 255)
            mask = Self.painting(document.strokes, on: mask)
            result.frames.append(ImageTools.applying(mask, to: frame) ?? frame)
        }
        return result
    }

    private func extractFrames(plan: FramePlan, keys: [Int], progress: (Double) -> Void) async throws {
        let wanted = Set(keys)
        frames = frames.filter { wanted.contains($0.key) }
        masks = masks.filter { wanted.contains($0.key) }
        let missing = keys.indices.filter { frames[keys[$0]] == nil }
        guard !missing.isEmpty else { return }
        try await source.forEachFrame(at: missing.map { plan.sourceTimes[$0] }) { position, image in
            try Task.checkCancellation()
            frames[keys[missing[position]]] = image
            progress(Double(position + 1) / Double(missing.count))
        }
    }

    private func segment(keys: [Int], settings: BackgroundSettings, progress: (Double) -> Void) throws -> [Mask?] {
        var relevant = settings
        relevant.edgeShrink = 0
        if settings.mode != .color {
            relevant.keyColor = .black
            relevant.tolerance = 0
        }
        if relevant != maskSettings {
            masks = [:]
            maskSettings = relevant
        }
        for (index, key) in keys.enumerated() {
            try Task.checkCancellation()
            if masks[key] == nil, let frame = frames[key] {
                masks.updateValue(try BackgroundRemover.mask(for: frame, settings: settings), forKey: key)
            }
            progress(Double(index + 1) / Double(keys.count))
        }
        return keys.map { masks[$0] ?? nil }
    }

    private static func painting(_ strokes: [BrushStroke], on mask: Mask) -> Mask {
        guard !strokes.isEmpty else { return mask }
        let width = CGFloat(mask.width), height = CGFloat(mask.height)
        return ImageTools.drawing(on: mask) { context in
            context.setLineCap(.round)
            context.setLineJoin(.round)
            for stroke in strokes {
                guard let first = stroke.points.first else { continue }
                context.setStrokeColor(gray: stroke.mode == .restore ? 1 : 0, alpha: 1)
                context.setLineWidth(CGFloat(stroke.width) * max(width, height))
                context.move(to: CGPoint(x: first.x * width, y: first.y * height))
                // Un toque sin arrastrar también debe pintar un punto.
                for point in stroke.points.count > 1 ? stroke.points.dropFirst() : stroke.points[...] {
                    context.addLine(to: CGPoint(x: point.x * width, y: point.y * height))
                }
                context.strokePath()
            }
        }
    }
}

extension Mask {
    /// Donde no se detectó sujeto usa la máscara vecina, y suaviza el parpadeo.
    static func fillingGaps(_ masks: [Mask?]) -> [Mask?] {
        guard let first = masks.compactMap({ $0 }).first else { return masks }
        var last = first
        let complete = masks.map { mask -> Mask in
            if let mask { last = mask }
            return last
        }
        return stabilized(complete)
    }
}

enum BackgroundRemover {
    /// `nil` si no hay nada reconocible que conservar.
    static func mask(for image: CGImage, settings: BackgroundSettings) throws -> Mask? {
        switch settings.mode {
        case .keep:
            return Mask(width: image.width, height: image.height, filledWith: 255)
        case .color:
            return ImageTools.withRGBA(image) {
                ChromaKey.mask(rgba: $0, width: image.width, height: image.height, key: settings.keyColor, tolerance: settings.tolerance)
            }
        case .subject:
            let request = VNGenerateForegroundInstanceMaskRequest()
            let handler = VNImageRequestHandler(cgImage: image)
            try handler.perform([request])
            guard let observation = request.results?.first, !observation.allInstances.isEmpty else { return nil }
            let buffer = try observation.generateScaledMaskForImage(forInstances: observation.allInstances, from: handler)
            return ImageTools.mask(from: buffer).flatMap { ImageTools.resized($0, width: image.width, height: image.height) }
        case .person:
            let request = VNGeneratePersonSegmentationRequest()
            request.qualityLevel = .accurate
            request.outputPixelFormat = kCVPixelFormatType_OneComponent8
            try VNImageRequestHandler(cgImage: image).perform([request])
            guard let buffer = request.results?.first?.pixelBuffer, let mask = ImageTools.mask(from: buffer) else { return nil }
            // Siempre devuelve una máscara, aunque no haya nadie.
            guard mask.pixels.contains(where: { $0 > 128 }) else { return nil }
            return ImageTools.resized(mask, width: image.width, height: image.height)
        }
    }

    static func detectBackgroundColor(in image: CGImage) -> RGBAColor? {
        ImageTools.withRGBA(image) {
            ChromaKey.dominantCornerColor(rgba: $0, width: image.width, height: image.height)
        }
    }
}
