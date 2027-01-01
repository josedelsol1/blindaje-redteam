import PhotosUI
import StickerCore
import SwiftUI

struct HomeView: View {
    @Environment(LibraryModel.self) private var library
    @State private var path: [UUID] = []
    @State private var editor: EditorModel?

    var body: some View {
        @Bindable var library = library
        NavigationStack(path: $path) {
            Group {
                if library.packs.isEmpty {
                    EmptyLibraryView { editor = EditorModel(source: $0) }
                } else {
                    packList
                }
            }
            .navigationTitle("Mis stickers")
            .navigationDestination(for: UUID.self) { PackView(packID: $0) }
            .toolbar {
                if !library.packs.isEmpty {
                    NewStickerMenu { editor = EditorModel(source: $0) } label: {
                        Label("Nuevo sticker", systemImage: "plus")
                    }
                }
            }
        }
        .errorAlert($library.errorMessage)
        .fullScreenCover(item: $editor) { model in
            EditorView(model: model, preferredPack: path.last) { packID in
                path = [packID]
            }
        }
    }

    private var packList: some View {
        List {
            ForEach(library.packs) { pack in
                NavigationLink(value: pack.id) { PackRow(pack: pack) }
            }
        }
    }
}

private struct PackRow: View {
    @Environment(LibraryModel.self) private var library
    let pack: StickerPack

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(pack.name).font(.headline)
                Text("\(pack.publisher) · \(pack.stickers.count) de \(WhatsAppLimits.stickersPerPack.upperBound)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                ForEach(pack.stickers.prefix(5)) { sticker in
                    Thumbnail(url: library.files.thumbnailURL(for: sticker.id), revision: sticker.revision)
                        .frame(width: 52, height: 52)
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

private struct Thumbnail: View {
    let url: URL
    let revision: Int
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image { Image(uiImage: image).resizable().scaledToFit() }
        }
        .task(id: revision) {
            image = await UIImage(contentsOfFile: url.path)?.byPreparingThumbnail(ofSize: CGSize(width: 160, height: 160))
        }
        .accessibilityHidden(true)
    }
}

private struct EmptyLibraryView: View {
    let onPick: (MediaSource) -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Crea tu primer sticker", systemImage: "face.smiling.inverse")
        } description: {
            Text("Elige un video, un GIF o una foto. Quita el fondo, agrega texto con movimiento y mándalo a WhatsApp.")
        } actions: {
            NewStickerMenu(onPick: onPick) {
                Text("Nuevo sticker").fontWeight(.semibold).padding(.horizontal, 12)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }
}

/// Botón que pregunta de dónde sale el sticker e importa el archivo.
struct NewStickerMenu<Content: View>: View {
    let onPick: (MediaSource) -> Void
    @ViewBuilder let label: Content

    @State private var isPickingPhotos = false
    @State private var isPickingFile = false
    @State private var photo: PhotosPickerItem?
    @State private var isImporting = false
    @State private var errorMessage: String?

    var body: some View {
        Menu {
            Button("Video, GIF o foto", systemImage: "photo.on.rectangle") { isPickingPhotos = true }
            Button("Desde Archivos", systemImage: "folder") { isPickingFile = true }
            Button("Solo texto", systemImage: "textformat") { onPick(.empty) }
        } label: {
            if isImporting { ProgressView().accessibilityLabel("Importando") } else { label }
        }
        .disabled(isImporting)
        .photosPicker(isPresented: $isPickingPhotos, selection: $photo, matching: .any(of: [.videos, .images]), preferredItemEncoding: .current)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            load { try await MediaImporter.load(item) }
        }
        .fileImporter(isPresented: $isPickingFile, allowedContentTypes: [.movie, .image]) { result in
            load { try await MediaImporter.load(file: result.get()) }
        }
        .errorAlert($errorMessage)
    }

    private func load(_ importer: @escaping () async throws -> MediaSource) {
        isImporting = true
        Task {
            defer { isImporting = false }
            do {
                onPick(try await importer())
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
