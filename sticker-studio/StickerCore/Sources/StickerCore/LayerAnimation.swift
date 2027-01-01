import Foundation

public enum AnimationKind: String, Codable, CaseIterable, Sendable {
    case none, pulse, bounce, shake, wobble, float, spin, blink, rainbow, typewriter

    /// Duración natural de un ciclo. `nil` = una sola vez por vuelta del sticker.
    var period: Double? {
        switch self {
        case .none, .typewriter: return nil
        case .pulse: return 1
        case .bounce: return 0.8
        case .shake: return 0.5
        case .wobble: return 1.2
        case .float, .spin, .rainbow: return 2
        case .blink: return 0.8
        }
    }

    /// Efectos que solo tienen sentido sobre texto.
    public var isTextOnly: Bool { self == .rainbow || self == .typewriter }
}

/// Deformación que aplica una animación en un instante dado.
public struct AnimationPose: Equatable, Sendable {
    /// Desplazamiento relativo al lado del lienzo.
    public var dx = 0.0
    public var dy = 0.0
    public var scale = 1.0
    public var rotation = 0.0
    public var opacity = 1.0
    /// Fracción del texto ya escrita.
    public var visibleFraction = 1.0
    public var hue: Double?

    public init() {}
}

public struct LayerAnimation: Codable, Hashable, Sendable {
    public var kind: AnimationKind = .none
    public var speed: Double = 1
    public var intensity: Double = 1

    public init(kind: AnimationKind = .none) {
        self.kind = kind
    }

    /// Siempre un número entero de ciclos, para que el sticker se repita sin saltos.
    public func cycles(loopDuration: Double) -> Int {
        guard let period = kind.period else { return 1 }
        return max(1, Int((loopDuration * speed / period).rounded()))
    }

    /// - Parameter progress: avance dentro del sticker, 0..<1.
    ///
    /// En `progress == 0` la capa está completa y en su sitio: WhatsApp deja el
    /// sticker detenido en el primer fotograma.
    public func pose(progress: Double, loopDuration: Double) -> AnimationPose {
        var pose = AnimationPose()
        let turns = progress * Double(cycles(loopDuration: loopDuration))
        let phase = turns - turns.rounded(.down)
        let wave = sin(2 * .pi * phase)

        switch kind {
        case .none:
            break
        case .pulse:
            // Encoge en vez de crecer: así nunca se sale del lienzo.
            pose.scale = 1 - 0.15 * intensity * (1 - cos(2 * .pi * phase)) / 2
        case .bounce:
            pose.dy = -0.08 * intensity * sin(.pi * phase)
        case .shake:
            pose.dx = 0.018 * intensity * sin(4 * .pi * phase)
            pose.rotation = 0.05 * intensity * wave
        case .wobble:
            pose.rotation = 0.16 * intensity * wave
        case .float:
            pose.dy = -0.03 * intensity * wave
            pose.dx = 0.012 * intensity * sin(4 * .pi * phase)
        case .spin:
            pose.rotation = 2 * .pi * phase
        case .blink:
            pose.opacity = phase < 0.6 ? 1 : 0
        case .rainbow:
            pose.hue = phase
        case .typewriter:
            if phase >= 0.35, phase < 0.8 {
                pose.visibleFraction = (phase - 0.35) / 0.45
            }
        }
        return pose
    }
}
