import Foundation

/// Requisitos oficiales de WhatsApp para stickers animados.
/// Fuente: https://github.com/WhatsApp/stickers/tree/main/iOS
public enum WhatsAppLimits {
    public static let canvasSize = 512
    public static let trayIconSize = 96
    public static let maxAnimatedBytes = 500 * 1024
    public static let maxTrayBytes = 50 * 1024
    public static let maxDurationMS = 10_000
    public static let minFrameDurationMS = 8
    public static let stickersPerPack = 3...30
    public static let maxNameLength = 128
    public static let maxEmojis = 3
}
