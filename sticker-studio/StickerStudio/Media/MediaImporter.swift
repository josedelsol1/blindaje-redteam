import AVFoundation
import CoreTransferable
import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Trae a la app un archivo elegido en Fotos o en Archivos.
enum MediaImporter {
    private struct PickedMovie: Transferable {
        let url: URL

        static var transferRepresentation: some TransferRepresentation {
            FileRepresentation(importedContentType: .movie) { received in
                PickedMovie(url: try MediaImporter.copyToTemporary(received.file))
            }
        }
    }

    static func load(_ item: PhotosPickerItem) async throws -> MediaSource {
        if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
            guard let movie = try await item.loadTransferable(type: PickedMovie.self) else { throw MediaError.unreadable }
            return try await MediaSource.load(url: await lightened(movie.url))
        }
        guard let data = try await item.loadTransferable(type: Data.self) else { throw MediaError.unreadable }
        return try await load(imageData: data)
    }

    static func load(file: URL) async throws -> MediaSource {
        let hasAccess = file.startAccessingSecurityScopedResource()
        defer { if hasAccess { file.stopAccessingSecurityScopedResource() } }
        let copy = try copyToTemporary(file)
        if UTType(filenameExtension: copy.pathExtension)?.conforms(to: .image) == true {
            return try await MediaSource.load(url: copy)
        }
        return try await MediaSource.load(url: await lightened(copy))
    }

    private static func load(imageData data: Data) async throws -> MediaSource {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let identifier = CGImageSourceGetType(source) as String?,
              let fileExtension = UTType(identifier)?.preferredFilenameExtension
        else { throw MediaError.unreadable }
        let url = temporaryURL(fileExtension: fileExtension)
        try data.write(to: url)
        return try await MediaSource.load(url: url)
    }

    /// Un video 4K del iPhone ocupa cientos de MB y el sticker mide 512 px:
    /// se guarda una copia reducida. Si falla, se usa el original.
    private static func lightened(_ url: URL) async -> URL {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size > 15_000_000,
              let session = AVAssetExportSession(asset: AVURLAsset(url: url), presetName: AVAssetExportPreset960x540)
        else { return url }
        let output = temporaryURL(fileExtension: "mp4")
        session.outputURL = output
        session.outputFileType = .mp4
        await session.export()
        guard session.status == .completed else { return url }
        try? FileManager.default.removeItem(at: url)
        return output
    }

    private static func copyToTemporary(_ url: URL) throws -> URL {
        let copy = temporaryURL(fileExtension: url.pathExtension)
        try FileManager.default.copyItem(at: url, to: copy)
        return copy
    }

    private static func temporaryURL(fileExtension: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("import-\(UUID().uuidString)")
            .appendingPathExtension(fileExtension)
    }
}
