import Foundation

public struct StickerItem: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var emojis: [String]
    /// Cambia en cada guardado para que la interfaz recargue la imagen.
    public var revision: Int

    public init(id: UUID = UUID(), emojis: [String] = [], revision: Int = 0) {
        self.id = id
        self.emojis = emojis
        self.revision = revision
    }
}

public struct StickerPack: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var publisher: String
    public var stickers: [StickerItem]

    public init(id: UUID = UUID(), name: String, publisher: String, stickers: [StickerItem] = []) {
        self.id = id
        self.name = name
        self.publisher = publisher
        self.stickers = stickers
    }
}

/// Archivos de la app: un índice de paquetes y una carpeta por sticker con el
/// original, los ajustes de edición y el WebP final.
public struct StickerLibrary: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    private var indexURL: URL { root.appendingPathComponent("packs.json") }

    public func folder(for sticker: UUID) -> URL { root.appendingPathComponent(sticker.uuidString, isDirectory: true) }
    public func webpURL(for sticker: UUID) -> URL { folder(for: sticker).appendingPathComponent("sticker.webp") }
    public func thumbnailURL(for sticker: UUID) -> URL { folder(for: sticker).appendingPathComponent("thumbnail.png") }
    private func documentURL(for sticker: UUID) -> URL { folder(for: sticker).appendingPathComponent("document.json") }

    /// Archivo original importado (video, GIF o foto), si lo hay.
    public func sourceURL(for sticker: UUID) -> URL? {
        let files = try? FileManager.default.contentsOfDirectory(at: folder(for: sticker), includingPropertiesForKeys: nil)
        return files?.first { $0.deletingPathExtension().lastPathComponent == "source" }
    }

    public func loadPacks() throws -> [StickerPack] {
        guard FileManager.default.fileExists(atPath: indexURL.path) else { return [] }
        return try JSONDecoder().decode([StickerPack].self, from: Data(contentsOf: indexURL))
    }

    public func savePacks(_ packs: [StickerPack]) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(packs).write(to: indexURL, options: .atomic)
    }

    public func loadDocument(for sticker: UUID) throws -> StickerDocument {
        try JSONDecoder().decode(StickerDocument.self, from: Data(contentsOf: documentURL(for: sticker)))
    }

    public func saveSticker(_ id: UUID, document: StickerDocument, webp: Data, thumbnail: Data, source: URL?) throws {
        let folder = folder(for: id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let source, source.standardizedFileURL != sourceURL(for: id)?.standardizedFileURL {
            if let old = sourceURL(for: id) { try FileManager.default.removeItem(at: old) }
            let target = folder.appendingPathComponent("source").appendingPathExtension(source.pathExtension)
            try FileManager.default.copyItem(at: source, to: target)
        }
        try webp.write(to: webpURL(for: id), options: .atomic)
        try thumbnail.write(to: thumbnailURL(for: id), options: .atomic)
        try JSONEncoder().encode(document).write(to: documentURL(for: id), options: .atomic)
    }

    public func deleteFiles(for sticker: UUID) throws {
        let folder = folder(for: sticker)
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        try FileManager.default.removeItem(at: folder)
    }
}
