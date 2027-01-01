import Foundation

/// Posición de la imagen de origen dentro del lienzo cuadrado.
/// Con `scale == 1` la imagen entra completa.
public struct Placement: Codable, Hashable, Sendable {
    public var center: UnitPoint2D = .center
    public var scale: Double = 1
    /// Radianes, sentido horario.
    public var rotation: Double = 0

    public init() {}

    public static let scaleRange = 0.2...6.0

    /// Tamaño con el que se dibuja la imagen, relativo al lado del lienzo.
    public func displaySize(imageWidth: Double, imageHeight: Double) -> (width: Double, height: Double) {
        let fit = scale / max(imageWidth, imageHeight, 1)
        return (imageWidth * fit, imageHeight * fit)
    }

    /// Escala necesaria para que la imagen cubra todo el lienzo.
    public static func fillScale(imageWidth: Double, imageHeight: Double) -> Double {
        max(imageWidth, imageHeight) / max(min(imageWidth, imageHeight), 1)
    }

    /// Lleva un punto del lienzo a coordenadas de la imagen de origen.
    public func imagePoint(fromCanvas point: UnitPoint2D, imageWidth: Double, imageHeight: Double) -> UnitPoint2D {
        let size = displaySize(imageWidth: imageWidth, imageHeight: imageHeight)
        let dx = point.x - center.x
        let dy = point.y - center.y
        let x = dx * cos(rotation) + dy * sin(rotation)
        let y = -dx * sin(rotation) + dy * cos(rotation)
        return UnitPoint2D(x / size.width + 0.5, y / size.height + 0.5)
    }
}
