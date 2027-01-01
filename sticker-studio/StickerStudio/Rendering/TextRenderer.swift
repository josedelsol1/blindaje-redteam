import StickerCore
import UIKit

/// Dibuja una capa de texto. Todas las medidas están en píxeles del lienzo de 512.
enum TextRenderer {
    private static let maxWidth: CGFloat = 496
    private static let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]

    /// Tamaño de la caja completa, incluidos borde y fondo.
    static func boxSize(of layer: TextLayer) -> CGSize {
        let text = textSize(of: layer)
        let inset = padding(of: layer)
        return CGSize(width: text.width + inset.width * 2, height: text.height + inset.height * 2)
    }

    static func contains(_ point: UnitPoint2D, layer: TextLayer) -> Bool {
        let side = Double(WhatsAppLimits.canvasSize)
        let dx = (point.x - layer.position.x) * side
        let dy = (point.y - layer.position.y) * side
        let x = dx * cos(layer.rotation) + dy * sin(layer.rotation)
        let y = -dx * sin(layer.rotation) + dy * cos(layer.rotation)
        let size = boxSize(of: layer)
        // Margen extra para que un emoji pequeño se pueda tocar con el dedo.
        return abs(x) <= max(size.width / 2, 36) && abs(y) <= max(size.height / 2, 36)
    }

    static func draw(_ layer: TextLayer, pose: AnimationPose, in context: CGContext) {
        guard !layer.text.isEmpty, pose.opacity > 0 else { return }
        let side = CGFloat(WhatsAppLimits.canvasSize)
        let size = textSize(of: layer)
        let inset = padding(of: layer)

        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: (layer.position.x + pose.dx) * side, y: (layer.position.y + pose.dy) * side)
        context.rotate(by: layer.rotation + pose.rotation)
        context.scaleBy(x: pose.scale, y: pose.scale)
        context.setAlpha(pose.opacity)
        if layer.hasShadow {
            // El desplazamiento no sigue la transformación: negativo es hacia abajo.
            context.setShadow(offset: CGSize(width: 0, height: -5), blur: 8, color: UIColor.black.withAlphaComponent(0.55).cgColor)
        }
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        UIGraphicsPushContext(context)

        if let background = layer.backgroundColor {
            let box = CGRect(
                x: -size.width / 2 - inset.width, y: -size.height / 2 - inset.height,
                width: size.width + inset.width * 2, height: size.height + inset.height * 2
            )
            UIColor(background).setFill()
            UIBezierPath(roundedRect: box, cornerRadius: min(box.height / 2, layer.fontSize * 0.35)).fill()
        }

        let frame = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
        if layer.strokeWidth > 0 {
            context.saveGState()
            context.setLineWidth(layer.strokeWidth * 2)
            context.setLineJoin(.round)
            context.setTextDrawingMode(.stroke)
            attributed(layer, color: layer.strokeColor, visibleFraction: pose.visibleFraction).draw(with: frame, options: options, context: nil)
            context.restoreGState()
        }
        context.setTextDrawingMode(.fill)
        let fill = pose.hue.map(RGBAColor.hue) ?? layer.color
        attributed(layer, color: fill, visibleFraction: pose.visibleFraction).draw(with: frame, options: options, context: nil)

        UIGraphicsPopContext()
        context.endTransparencyLayer()
    }

    private static func textSize(of layer: TextLayer) -> CGSize {
        let bounds = attributed(layer, color: layer.color, visibleFraction: 1)
            .boundingRect(with: CGSize(width: maxWidth, height: .greatestFiniteMagnitude), options: options, context: nil)
        return CGSize(width: ceil(bounds.width), height: ceil(bounds.height))
    }

    private static func padding(of layer: TextLayer) -> CGSize {
        guard layer.backgroundColor != nil else { return CGSize(width: layer.strokeWidth, height: layer.strokeWidth) }
        return CGSize(width: layer.fontSize * 0.32 + layer.strokeWidth, height: layer.fontSize * 0.14 + layer.strokeWidth)
    }

    private static func attributed(_ layer: TextLayer, color: RGBAColor, visibleFraction: Double) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let string = NSMutableAttributedString(string: layer.text, attributes: [
            .font: StickerFont.named(layer.fontID).uiFont(size: layer.fontSize),
            .foregroundColor: UIColor(color),
            .paragraphStyle: paragraph,
        ])
        if visibleFraction < 1 {
            // Las letras pendientes se vuelven transparentes para que el texto no se recoloque.
            let shown = layer.text.prefix(Int((Double(layer.text.count) * visibleFraction).rounded()))
            let hidden = NSRange(shown.endIndex..<layer.text.endIndex, in: layer.text)
            string.addAttribute(.foregroundColor, value: UIColor.clear, range: hidden)
        }
        return string
    }
}

extension UIColor {
    convenience init(_ color: RGBAColor) {
        self.init(red: color.red, green: color.green, blue: color.blue, alpha: color.alpha)
    }
}
