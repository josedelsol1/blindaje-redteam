import CoreGraphics
import Foundation
import StickerCore
import UIKit

/// Único lugar donde se dibuja un sticker: la vista previa y el archivo final
/// usan exactamente el mismo código.
enum StickerRenderer {
    private static let side = WhatsAppLimits.canvasSize

    /// - Parameter position: índice dentro de `clip.plan.order`.
    static func render(_ document: StickerDocument, clip: ProcessedClip, position: Int) -> CGContext? {
        guard let context = canvas() else { return nil }
        let progress = Double(position) / Double(clip.plan.order.count)
        let duration = clip.plan.duration

        if let image = clip.image(at: position), let media = mediaLayer(image, document: document, pose: document.mediaAnimation.pose(progress: progress, loopDuration: duration)) {
            if document.outline.isEnabled, let outline = outlineLayer(of: media, document.outline) {
                draw(outline, in: bounds, context: context)
            }
            draw(media, in: bounds, context: context)
        }
        for layer in document.texts where layer.isVisible(atProgress: progress) {
            TextRenderer.draw(layer, pose: layer.animation.pose(progress: progress, loopDuration: duration), in: context)
        }
        return context
    }

    /// Dibuja todos los fotogramas y busca la mejor calidad que acepte WhatsApp.
    static func export(
        _ document: StickerDocument, clip: ProcessedClip,
        onProgress: @Sendable (ExportStep) -> Void
    ) throws -> ExportedSticker {
        let store = try FrameStore(width: side, height: side)
        var thumbnail: Data?
        let count = clip.plan.order.count
        for position in 0..<count {
            try Task.checkCancellation()
            try autoreleasepool {
                guard let context = render(document, clip: clip, position: position), let data = context.data else {
                    throw WebPError.encodingFailed("No se pudo dibujar un fotograma.")
                }
                try store.append(
                    premultiplied: UnsafeRawBufferPointer(start: data, count: context.bytesPerRow * side),
                    bytesPerRow: context.bytesPerRow
                )
                if position == 0 { thumbnail = context.makeImage().flatMap { UIImage(cgImage: $0).pngData() } }
            }
            onProgress(.drawing(Double(position + 1) / Double(count)))
        }
        try store.finish()

        let result = try AnimatedWebP.encodeFitting(frames: store, frameDurationMS: clip.plan.frameDurationMS) {
            onProgress(.compressing(attempt: $0))
        }
        try WebPInfo(data: result.data).validateForWhatsApp()
        guard let thumbnail else { throw WebPError.encodingFailed("No se pudo crear la miniatura.") }
        return ExportedSticker(webp: result.data, thumbnail: thumbnail)
    }

    // MARK: - Capas

    private static var bounds: CGRect { CGRect(x: 0, y: 0, width: side, height: side) }

    /// Lienzo transparente con el origen arriba a la izquierda.
    private static func canvas() -> CGContext? {
        guard let context = ImageTools.makeContext(width: side, height: side) else { return nil }
        context.translateBy(x: 0, y: CGFloat(side))
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .high
        return context
    }

    /// `CGContext.draw` espera el eje Y hacia arriba; aquí va hacia abajo.
    private static func draw(_ image: CGImage, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    private static func mediaLayer(_ image: CGImage, document: StickerDocument, pose: AnimationPose) -> CGImage? {
        guard let context = canvas() else { return nil }
        let length = CGFloat(side)
        let placement = document.placement
        let center = CGPoint(x: placement.center.x * length, y: placement.center.y * length)
        let pivot = document.shape == .free ? center : CGPoint(x: length / 2, y: length / 2)

        context.setAlpha(pose.opacity)
        context.translateBy(x: pivot.x + pose.dx * length, y: pivot.y + pose.dy * length)
        context.rotate(by: pose.rotation)
        context.scaleBy(x: pose.scale, y: pose.scale)
        context.translateBy(x: -pivot.x, y: -pivot.y)

        // Deja sitio para que el borde de la figura no se corte contra el lienzo.
        let frame = bounds.insetBy(dx: 2, dy: 2).insetBy(
            dx: document.outline.isEnabled ? document.outline.width : 0,
            dy: document.outline.isEnabled ? document.outline.width : 0
        )
        switch document.shape {
        case .free: break
        case .circle:
            context.addEllipse(in: frame)
            context.clip()
        case .rounded:
            context.addPath(CGPath(roundedRect: frame, cornerWidth: 72, cornerHeight: 72, transform: nil))
            context.clip()
        }

        let size = placement.displaySize(imageWidth: Double(image.width), imageHeight: Double(image.height))
        context.translateBy(x: center.x, y: center.y)
        context.rotate(by: placement.rotation)
        let width = size.width * length, height = size.height * length
        draw(image, in: CGRect(x: -width / 2, y: -height / 2, width: width, height: height), context: context)
        return context.makeImage()
    }

    /// Silueta engrosada: copias de la capa desplazadas en círculo y teñidas de un color.
    private static func outlineLayer(of image: CGImage, _ outline: Outline) -> CGImage? {
        guard let context = canvas() else { return nil }
        context.interpolationQuality = .low
        for (radius, steps) in [(outline.width, 24), (outline.width / 2, 12)] {
            for step in 0..<steps {
                let angle = 2 * Double.pi * Double(step) / Double(steps)
                draw(image, in: bounds.offsetBy(dx: cos(angle) * radius, dy: sin(angle) * radius), context: context)
            }
        }
        context.setBlendMode(.sourceIn)
        context.setFillColor(UIColor(outline.color).cgColor)
        context.fill(bounds)
        return context.makeImage()
    }
}

enum ExportStep: Sendable {
    case drawing(Double)
    case compressing(attempt: Int)
}

struct ExportedSticker: Sendable {
    let webp: Data
    let thumbnail: Data
}
