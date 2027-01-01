import StickerCore
import SwiftUI

struct SaveSheet: View {
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    let model: EditorModel
    let preferredPack: UUID?
    let onSaved: (UUID) -> Void

    /// `nil` = crear un paquete nuevo.
    @State private var packID: UUID?
    @State private var newName = ""
    @State private var publisher = ""
    @State private var emojiText = ""
    @State private var progress: String?
    @State private var errorMessage: String?
    @State private var saving: Task<Void, Never>?

    private var availablePacks: [StickerPack] {
        library.packs.filter { pack in
            pack.stickers.count < WhatsAppLimits.stickersPerPack.upperBound || pack.stickers.contains { $0.id == model.id }
        }
    }

    private var isReady: Bool {
        packID != nil || (!newName.trimmed.isEmpty && !publisher.trimmed.isEmpty)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Paquete", selection: $packID) {
                        ForEach(availablePacks) { Text($0.name).tag(Optional($0.id)) }
                        Text("Nuevo paquete").tag(UUID?.none)
                    }
                    if packID == nil {
                        TextField("Nombre del paquete", text: $newName)
                        TextField("Autor", text: $publisher)
                    }
                }
                Section {
                    TextField("😂 🎉 ❤️", text: $emojiText)
                        .accessibilityLabel("Emojis")
                        .onChange(of: emojiText) { _, text in
                            let limited = text.emojis.prefix(WhatsAppLimits.maxEmojis).joined()
                            if limited != text { emojiText = limited }
                        }
                } footer: {
                    Text("Hasta 3 emojis para encontrarlo al buscar en WhatsApp. Es opcional.")
                }
                if let progress {
                    Section {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text(progress)
                        }
                    }
                }
            }
            .disabled(saving != nil)
            .navigationTitle("Guardar sticker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }.disabled(saving != nil)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", action: save).disabled(!isReady || saving != nil)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(saving != nil)
        .errorAlert($errorMessage)
        .onAppear(perform: prefill)
    }

    private func prefill() {
        let owner = library.packs.first { $0.stickers.contains { $0.id == model.id } }
        let candidates = [owner?.id, preferredPack, availablePacks.first?.id].compactMap { $0 }
        packID = candidates.first { id in availablePacks.contains { $0.id == id } }
        publisher = library.packs.first?.publisher ?? ""
        emojiText = owner?.stickers.first { $0.id == model.id }?.emojis.joined() ?? ""
    }

    private func save() {
        progress = "Preparando"
        saving = Task {
            defer {
                saving = nil
                progress = nil
            }
            do {
                let exported = try await model.export { step in
                    Task { @MainActor in
                        guard saving != nil else { return }
                        switch step {
                        case .drawing(let value): progress = "Dibujando \(value.formatted(.percent.precision(.fractionLength(0))))"
                        case .compressing(let attempt): progress = "Ajustando a 500 KB, intento \(attempt)"
                        }
                    }
                }
                // El paquete se crea al final: si la exportación falla no queda uno vacío.
                let target = try packID ?? library.createPack(name: newName, publisher: publisher).id
                try library.save(
                    exported, id: model.id, document: model.document, source: model.source.url,
                    emojis: emojiText.emojis, packID: target
                )
                onSaved(target)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
