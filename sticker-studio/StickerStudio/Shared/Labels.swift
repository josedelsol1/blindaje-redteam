import StickerCore

// Nombres en pantalla de las opciones del núcleo.

extension AnimationKind {
    var label: String {
        switch self {
        case .none: return "Ninguna"
        case .pulse: return "Latido"
        case .bounce: return "Rebote"
        case .shake: return "Temblor"
        case .wobble: return "Balanceo"
        case .float: return "Flotar"
        case .spin: return "Girar"
        case .blink: return "Parpadeo"
        case .rainbow: return "Arcoíris"
        case .typewriter: return "Escribir"
        }
    }

    var symbol: String {
        switch self {
        case .none: return "nosign"
        case .pulse: return "heart.fill"
        case .bounce: return "arrow.up.and.down"
        case .shake: return "iphone.radiowaves.left.and.right"
        case .wobble: return "metronome"
        case .float: return "cloud"
        case .spin: return "arrow.clockwise"
        case .blink: return "lightbulb"
        case .rainbow: return "rainbow"
        case .typewriter: return "keyboard"
        }
    }
}

extension BackgroundMode {
    var label: String {
        switch self {
        case .keep: return "Original"
        case .subject: return "Sujeto"
        case .person: return "Persona"
        case .color: return "Color"
        }
    }

    var symbol: String {
        switch self {
        case .keep: return "photo"
        case .subject: return "pawprint"
        case .person: return "person.fill"
        case .color: return "eyedropper"
        }
    }

    var help: String {
        switch self {
        case .keep: return "Conserva el fondo del original."
        case .subject: return "Recorta lo principal: mascotas, personas u objetos."
        case .person: return "Recorta solo a las personas."
        case .color: return "Borra un color, como una pantalla verde o una pared lisa."
        }
    }
}

extension LoopMode {
    var label: String {
        switch self {
        case .normal: return "Normal"
        case .reverse: return "Al revés"
        case .boomerang: return "Boomerang"
        }
    }
}

extension CanvasShape {
    var label: String {
        switch self {
        case .free: return "Libre"
        case .rounded: return "Cuadrado"
        case .circle: return "Círculo"
        }
    }
}
