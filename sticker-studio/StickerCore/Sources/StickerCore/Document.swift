import Foundation

// Todo lo que el usuario puede editar de un sticker. Es un valor simple y
// Codable: así deshacer/rehacer y volver a editar un sticker guardado salen gratis.

public struct RGBAColor: Codable, Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public static let white = RGBAColor(1, 1, 1)
    public static let black = RGBAColor(0, 0, 0)
    public static let chromaGreen = RGBAColor(0, 0.8, 0.2)

    /// Color puro de la rueda cromática (saturación y brillo al máximo).
    public static func hue(_ hue: Double) -> RGBAColor {
        let h = (hue - hue.rounded(.down)) * 6
        let x = 1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)
        switch Int(h) {
        case 0: return RGBAColor(1, x, 0)
        case 1: return RGBAColor(x, 1, 0)
        case 2: return RGBAColor(0, 1, x)
        case 3: return RGBAColor(0, x, 1)
        case 4: return RGBAColor(x, 0, 1)
        default: return RGBAColor(1, 0, x)
        }
    }
}

/// Punto normalizado: (0,0) arriba a la izquierda, (1,1) abajo a la derecha.
public struct UnitPoint2D: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    public static let center = UnitPoint2D(0.5, 0.5)
}

public enum MediaKind: String, Codable, Sendable {
    case video, animatedImage, photo, none

    /// Fotos y stickers de solo texto no tienen línea de tiempo propia.
    public var isStill: Bool { self == .photo || self == .none }
}

public enum LoopMode: String, Codable, CaseIterable, Sendable {
    case normal, reverse, boomerang
}

public struct ClipSettings: Codable, Hashable, Sendable {
    public var start: Double = 0
    public var end: Double = 3
    public var speed: Double = 1
    public var framesPerSecond: Int = 12
    public var loop: LoopMode = .normal
    /// Duración de la animación cuando el origen es una foto o solo texto.
    public var stillDuration: Double = 2

    public init() {}
}

public enum BackgroundMode: String, Codable, CaseIterable, Sendable {
    /// Conserva el fondo original.
    case keep
    /// Separa cualquier objeto principal: mascotas, personas, cosas.
    case subject
    /// Especializado en personas.
    case person
    /// Elimina un color (pantalla verde).
    case color
}

public struct BackgroundSettings: Codable, Hashable, Sendable {
    public var mode: BackgroundMode = .keep
    public var keyColor: RGBAColor = .chromaGreen
    public var tolerance: Double = 0.3
    /// Píxeles que se recortan hacia adentro para quitar halos.
    public var edgeShrink: Int = 1

    public init() {}
}

public struct BrushStroke: Codable, Hashable, Sendable {
    public enum Mode: String, Codable, Sendable { case erase, restore }

    public var mode: Mode
    /// Puntos normalizados respecto a la imagen de origen, no al lienzo.
    public var points: [UnitPoint2D]
    /// Grosor relativo al lado mayor de la imagen de origen.
    public var width: Double

    public init(mode: Mode, points: [UnitPoint2D], width: Double) {
        self.mode = mode
        self.points = points
        self.width = width
    }
}

public struct Outline: Codable, Hashable, Sendable {
    public var isEnabled = false
    public var color: RGBAColor = .white
    /// Grosor en píxeles del lienzo de 512. WhatsApp recomienda 8.
    public var width: Double = 8

    public init() {}
}

public enum CanvasShape: String, Codable, CaseIterable, Sendable {
    case free, rounded, circle
}

public struct TextLayer: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var text: String
    public var fontID: String = "rounded"
    /// Tamaño en píxeles del lienzo de 512.
    public var fontSize: Double = 64
    public var color: RGBAColor = .white
    public var strokeColor: RGBAColor = .black
    public var strokeWidth: Double = 6
    public var backgroundColor: RGBAColor?
    public var hasShadow = false
    public var position = UnitPoint2D(0.5, 0.82)
    /// Radianes, sentido horario.
    public var rotation: Double = 0
    public var animation = LayerAnimation()
    /// Tramo del sticker (0...1) en el que se ve la capa.
    public var visibleFrom: Double = 0
    public var visibleTo: Double = 1

    public init(text: String) {
        self.text = text
    }

    public static let fontSizeRange = 16.0...320.0

    public func isVisible(atProgress progress: Double) -> Bool {
        progress >= visibleFrom && (progress < visibleTo || visibleTo >= 1)
    }
}

public struct StickerDocument: Codable, Hashable, Sendable {
    public var mediaKind: MediaKind
    public var clip = ClipSettings()
    public var background = BackgroundSettings()
    public var strokes: [BrushStroke] = []
    public var placement = Placement()
    public var shape: CanvasShape = .free
    public var outline = Outline()
    public var mediaAnimation = LayerAnimation()
    public var texts: [TextLayer] = []

    public init(mediaKind: MediaKind) {
        self.mediaKind = mediaKind
        // Una foto quieta no es un sticker animado y WhatsApp la rechazaría.
        if mediaKind == .photo { mediaAnimation.kind = .pulse }
    }
}
