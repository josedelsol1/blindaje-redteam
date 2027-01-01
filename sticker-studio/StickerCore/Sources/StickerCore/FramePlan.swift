import Foundation

/// Decide qué instantes del video se extraen y en qué orden se reproducen,
/// respetando siempre el máximo de 10 segundos de WhatsApp.
public struct FramePlan: Equatable, Sendable {
    /// Instantes (segundos) del origen, sin repetir.
    public let sourceTimes: [Double]
    /// Orden de reproducción: índices dentro de `sourceTimes`.
    public let order: [Int]
    public let frameDurationMS: Int

    public var durationMS: Int { order.count * frameDurationMS }
    public var duration: Double { Double(durationMS) / 1000 }

    /// Más fotogramas que esto no caben con calidad decente en 500 KB.
    public static let maxFrames = 100

    public init(mediaKind: MediaKind, clip: ClipSettings, sourceDuration: Double) {
        let requestedMS = max(WhatsAppLimits.minFrameDurationMS, Int((1000 / Double(max(clip.framesPerSecond, 1))).rounded()))
        let isStill = mediaKind.isStill
        let boomerang = !isStill && clip.loop == .boomerang
        let speed = max(clip.speed, 0.1)

        let start = min(max(clip.start, 0), max(sourceDuration, 0))
        let end = min(max(clip.end, start), max(sourceDuration, start))
        let seconds = isStill ? clip.stillDuration : (end - start) / speed

        let limitMS = boomerang ? WhatsAppLimits.maxDurationMS / 2 : WhatsAppLimits.maxDurationMS
        let clipMS = min(max(Int((seconds * 1000).rounded()), 0), limitMS)
        let maxUnique = boomerang ? Self.maxFrames / 2 + 1 : Self.maxFrames

        let frameMS = max(requestedMS, (clipMS + maxUnique - 1) / maxUnique)
        let count = min(max(2, clipMS / frameMS), maxUnique)
        frameDurationMS = frameMS

        if isStill {
            sourceTimes = [0]
            order = Array(repeating: 0, count: count)
            return
        }

        sourceTimes = (0..<count).map { min(start + Double($0 * frameMS) / 1000 * speed, max(sourceDuration, 0)) }
        let forward = Array(0..<count)
        switch clip.loop {
        case .normal: order = forward
        case .reverse: order = forward.reversed()
        case .boomerang: order = forward + forward.dropFirst().dropLast().reversed()
        }
    }

    /// Tramo máximo del origen que se puede usar con estos ajustes.
    public static func maxSourceSpan(clip: ClipSettings) -> Double {
        let output = Double(WhatsAppLimits.maxDurationMS) / 1000
        return (clip.loop == .boomerang ? output / 2 : output) * clip.speed
    }
}
