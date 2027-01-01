import StickerCore
import SwiftUI

struct PackView: View {
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    let packID: UUID

    @State private var editor: EditorModel?
    @State private var isRenaming = false
    @State private var isConfirmingDelete = false
    @State private var stickerToDelete: StickerItem?
    @State private var isSending = false
    @State private var errorMessage: String?

    var body: some View {
        if let pack = library.pack(packID) {
            content(pack)
        } else {
            ContentUnavailableView("Este paquete ya no existe", systemImage: "trash")
        }
    }

    private func content(_ pack: StickerPack) -> some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], spacing: 12) {
                ForEach(pack.stickers) { sticker in
                    cell(sticker, in: pack)
                }
                if pack.stickers.count < WhatsAppLimits.stickersPerPack.upperBound {
                    NewStickerMenu { editor = EditorModel(source: $0) } label: {
                        Image(systemName: "plus")
                            .font(.title)
                            .frame(maxWidth: .infinity)
                            .aspectRatio(1, contentMode: .fit)
                            .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 16))
                            .accessibilityLabel("Agregar sticker")
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle(pack.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu("Opciones", systemImage: "ellipsis.circle") {
                Button("Cambiar nombre", systemImage: "pencil") { isRenaming = true }
                Button("Eliminar paquete", systemImage: "trash", role: .destructive) { isConfirmingDelete = true }
            }
        }
        .safeAreaInset(edge: .bottom) { sendBar(pack) }
        .sheet(isPresented: $isRenaming) { RenamePackSheet(pack: pack) }
        .confirmationDialog("¿Eliminar «\(pack.name)» y sus \(pack.stickers.count) stickers?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Eliminar paquete", role: .destructive) {
                library.deletePack(packID)
                dismiss()
            }
        } message: {
            Text("Lo que ya agregaste a WhatsApp seguirá allí.")
        }
        .confirmationDialog("¿Eliminar este sticker?", isPresented: Binding(
            get: { stickerToDelete != nil }, set: { if !$0 { stickerToDelete = nil } }
        ), titleVisibility: .visible, presenting: stickerToDelete) { sticker in
            Button("Eliminar sticker", role: .destructive) { library.deleteSticker(sticker.id, from: packID) }
        }
        .errorAlert($errorMessage)
        .fullScreenCover(item: $editor) { model in
            EditorView(model: model, preferredPack: packID) { _ in }
        }
    }

    private func cell(_ sticker: StickerItem, in pack: StickerPack) -> some View {
        let url = library.files.webpURL(for: sticker.id)
        return Button { edit(sticker) } label: {
            AnimatedWebPView(url: url, revision: sticker.revision)
                .aspectRatio(1, contentMode: .fit)
                .padding(6)
                .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sticker \(sticker.emojis.joined(separator: " "))")
        .accessibilityHint("Abre el editor")
        .contextMenu {
            Button("Editar", systemImage: "slider.horizontal.3") { edit(sticker) }
            if pack.stickers.first?.id != sticker.id {
                Button("Poner primero (icono del paquete)", systemImage: "arrow.up.to.line") {
                    library.moveToFront(sticker.id, in: packID)
                }
            }
            ShareLink(item: url) { Label("Compartir archivo WebP", systemImage: "square.and.arrow.up") }
            Button("Eliminar", systemImage: "trash", role: .destructive) { stickerToDelete = sticker }
        }
    }

    private func sendBar(_ pack: StickerPack) -> some View {
        let missing = WhatsAppLimits.stickersPerPack.lowerBound - pack.stickers.count
        return VStack(spacing: 8) {
            if missing > 0 {
                Text("WhatsApp pide al menos 3 stickers: \(missing == 1 ? "falta 1" : "faltan \(missing)").")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Button { send(pack) } label: {
                Group {
                    if isSending { ProgressView() } else { Text("Agregar a WhatsApp").fontWeight(.semibold) }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(missing > 0 || isSending)
        }
        .padding(16)
        .background(.bar)
    }

    private func send(_ pack: StickerPack) {
        isSending = true
        Task {
            defer { isSending = false }
            do { try await library.sendToWhatsApp(pack) } catch { errorMessage = error.localizedDescription }
        }
    }

    private func edit(_ sticker: StickerItem) {
        Task {
            do {
                let document = try library.files.loadDocument(for: sticker.id)
                var source = MediaSource.empty
                if let url = library.files.sourceURL(for: sticker.id) { source = try await MediaSource.load(url: url) }
                editor = EditorModel(source: source, id: sticker.id, document: document)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

private struct RenamePackSheet: View {
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    let pack: StickerPack
    @State private var name: String
    @State private var publisher: String

    init(pack: StickerPack) {
        self.pack = pack
        _name = State(initialValue: pack.name)
        _publisher = State(initialValue: pack.publisher)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nombre", text: $name)
                TextField("Autor", text: $publisher)
            }
            .navigationTitle("Cambiar nombre")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        library.rename(pack.id, name: name, publisher: publisher)
                        dismiss()
                    }
                    .disabled(name.trimmed.isEmpty || publisher.trimmed.isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
