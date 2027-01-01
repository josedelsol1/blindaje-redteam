import Foundation

public enum PackError: LocalizedError, Equatable {
    case emptyName
    case nameTooLong
    case wrongStickerCount(Int)
    case trayIconTooLarge
    case invalidSticker(position: Int, reason: String)

    public var errorDescription: String? {
        switch self {
        case .emptyName:
            return "El paquete necesita un nombre y un autor."
        case .nameTooLong:
            return "El nombre y el autor pueden tener hasta \(WhatsAppLimits.maxNameLength) caracteres."
        case .wrongStickerCount(let count):
            let range = WhatsAppLimits.stickersPerPack
            return "WhatsApp pide entre \(range.lowerBound) y \(range.upperBound) stickers por paquete y este tiene \(count)."
        case .trayIconTooLarge:
            return "El icono del paquete pesa demasiado."
        case .invalidSticker(let position, let reason):
            return "Sticker \(position): \(reason)"
        }
    }
}

/// Construye el JSON que WhatsApp lee del portapapeles.
public enum WhatsAppPayload {
    private struct Payload: Encodable {
        struct Sticker: Encodable {
            let image_data: String
            let emojis: [String]
        }

        let identifier: String
        let name: String
        let publisher: String
        let tray_image: String
        let animated_sticker_pack: Bool
        let stickers: [Sticker]
    }

    public static func make(pack: StickerPack, trayPNG: Data, webp: (StickerItem) throws -> Data) throws -> Data {
        let name = pack.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let publisher = pack.publisher.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !publisher.isEmpty else { throw PackError.emptyName }
        guard max(name.count, publisher.count) <= WhatsAppLimits.maxNameLength else { throw PackError.nameTooLong }
        guard WhatsAppLimits.stickersPerPack.contains(pack.stickers.count) else {
            throw PackError.wrongStickerCount(pack.stickers.count)
        }
        guard trayPNG.count <= WhatsAppLimits.maxTrayBytes else { throw PackError.trayIconTooLarge }

        let stickers = try pack.stickers.enumerated().map { index, item -> Payload.Sticker in
            do {
                let data = try webp(item)
                try WebPInfo(data: data).validateForWhatsApp()
                return .init(image_data: data.base64EncodedString(), emojis: Array(item.emojis.prefix(WhatsAppLimits.maxEmojis)))
            } catch {
                throw PackError.invalidSticker(position: index + 1, reason: error.localizedDescription)
            }
        }
        return try JSONEncoder().encode(Payload(
            identifier: "stickerstudio.\(pack.id.uuidString)",
            name: name,
            publisher: publisher,
            tray_image: trayPNG.base64EncodedString(),
            animated_sticker_pack: true,
            stickers: stickers
        ))
    }
}
