import Foundation
import Observation
import StickerCore
import UIKit

@MainActor
@Observable
final class LibraryModel {
    private(set) var packs: [StickerPack] = []
    var errorMessage: String?

    let files: StickerLibrary

    init(root: URL = URL.documentsDirectory.appending(path: "Stickers")) {
        files = StickerLibrary(root: root)
        do {
            packs = try files.loadPacks()
        } catch {
            // No se sobrescribe un índice ilegible: se aparta por si se puede recuperar.
            let index = root.appending(path: "packs.json")
            try? FileManager.default.moveItem(at: index, to: root.appending(path: "packs-\(Int(Date.now.timeIntervalSince1970)).json"))
            errorMessage = "No se pudo leer tu colección de stickers. Se guardó una copia del archivo dañado."
        }
    }

    func pack(_ id: UUID) -> StickerPack? {
        packs.first { $0.id == id }
    }

    /// Un fallo al guardar deja la colección como estaba.
    private func update(_ change: (inout [StickerPack]) -> Void) throws {
        var copy = packs
        change(&copy)
        try files.savePacks(copy)
        packs = copy
    }

    private func perform(_ change: (inout [StickerPack]) -> Void) {
        do { try update(change) } catch { errorMessage = error.localizedDescription }
    }

    @discardableResult
    func createPack(name: String, publisher: String) throws -> StickerPack {
        let pack = StickerPack(name: name.trimmed, publisher: publisher.trimmed)
        try update { $0.insert(pack, at: 0) }
        return pack
    }

    func rename(_ id: UUID, name: String, publisher: String) {
        perform { packs in
            guard let index = packs.firstIndex(where: { $0.id == id }) else { return }
            packs[index].name = name.trimmed
            packs[index].publisher = publisher.trimmed
        }
    }

    func deletePack(_ id: UUID) {
        guard let pack = pack(id) else { return }
        perform { $0.removeAll { $0.id == id } }
        guard self.pack(id) == nil else { return }
        for sticker in pack.stickers { try? files.deleteFiles(for: sticker.id) }
    }

    func deleteSticker(_ id: UUID, from packID: UUID) {
        editStickers(of: packID) { $0.removeAll { $0.id == id } }
        guard pack(packID)?.stickers.contains(where: { $0.id == id }) != true else { return }
        try? files.deleteFiles(for: id)
    }

    /// El primer sticker es también el icono del paquete.
    func moveToFront(_ id: UUID, in packID: UUID) {
        editStickers(of: packID) { stickers in
            guard let index = stickers.firstIndex(where: { $0.id == id }) else { return }
            stickers.insert(stickers.remove(at: index), at: 0)
        }
    }

    private func editStickers(of packID: UUID, _ change: (inout [StickerItem]) -> Void) {
        perform { packs in
            guard let index = packs.firstIndex(where: { $0.id == packID }) else { return }
            change(&packs[index].stickers)
        }
    }

    /// Guarda un sticker nuevo o reemplaza el que se estaba editando.
    func save(_ exported: ExportedSticker, id: UUID, document: StickerDocument, source: URL?, emojis: [String], packID: UUID) throws {
        try files.saveSticker(id, document: document, webp: exported.webp, thumbnail: exported.thumbnail, source: source)
        try update { packs in
            let previous = packs.flatMap(\.stickers).first { $0.id == id }
            let item = StickerItem(id: id, emojis: emojis, revision: (previous?.revision ?? 0) + 1)
            for index in packs.indices {
                if packs[index].id == packID, let position = packs[index].stickers.firstIndex(where: { $0.id == id }) {
                    packs[index].stickers[position] = item
                } else {
                    packs[index].stickers.removeAll { $0.id == id }
                    if packs[index].id == packID { packs[index].stickers.append(item) }
                }
            }
        }
    }

    // MARK: - WhatsApp

    func sendToWhatsApp(_ pack: StickerPack) async throws {
        guard UIApplication.shared.canOpenURL(URL(string: "whatsapp://")!) else { throw SendError.notInstalled }
        let files = files
        let payload = try await Task.detached {
            guard let first = pack.stickers.first else { throw PackError.wrongStickerCount(0) }
            let tray = try Self.trayIcon(from: files.thumbnailURL(for: first.id))
            return try WhatsAppPayload.make(pack: pack, trayPNG: tray) { try Data(contentsOf: files.webpURL(for: $0.id)) }
        }.value

        UIPasteboard.general.setItems(
            [["net.whatsapp.third-party.sticker-pack": payload]],
            options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(60)]
        )
        guard await UIApplication.shared.open(URL(string: "whatsapp://stickerPack")!) else { throw SendError.couldNotOpen }
    }

    nonisolated private static func trayIcon(from url: URL) throws -> Data {
        let size = CGSize(width: WhatsAppLimits.trayIconSize, height: WhatsAppLimits.trayIconSize)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        format.preferredRange = .standard
        guard let image = UIImage(contentsOfFile: url.path) else { throw MediaError.unreadable }
        return UIGraphicsImageRenderer(size: size, format: format).pngData { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

enum SendError: LocalizedError {
    case notInstalled
    case couldNotOpen

    var errorDescription: String? {
        switch self {
        case .notInstalled: return "WhatsApp no está instalado en este iPhone."
        case .couldNotOpen: return "No se pudo abrir WhatsApp. Inténtalo de nuevo."
        }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Los emojis del texto, ignorando lo demás.
    var emojis: [String] {
        filter { character in
            guard let scalar = character.unicodeScalars.first else { return false }
            return scalar.properties.isEmojiPresentation || (scalar.properties.isEmoji && character.unicodeScalars.count > 1)
        }.map(String.init)
    }
}
