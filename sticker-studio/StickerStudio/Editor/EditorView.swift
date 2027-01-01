import StickerCore
import SwiftUI

struct EditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State var model: EditorModel
    let preferredPack: UUID?
    let onSaved: (UUID) -> Void

    @State private var isSaving = false
    @State private var isConfirmingExit = false
    @State private var previewBackground = PreviewBackground.transparent

    enum PreviewBackground: CaseIterable {
        case transparent, light, dark

        var label: String {
            switch self {
            case .transparent: return "Transparente"
            case .light: return "Chat claro"
            case .dark: return "Chat oscuro"
            }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                canvas
                transport
                Divider()
                ScrollView {
                    panel.padding(16)
                }
                .scrollDismissesKeyboard(.interactively)
                .frame(maxWidth: 600)
                toolBar
            }
            .navigationTitle(model.isNew ? "Nuevo sticker" : "Editar sticker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") {
                        if model.isNew || model.canUndo { isConfirmingExit = true } else { dismiss() }
                    }
                    .confirmationDialog("¿Salir sin guardar?", isPresented: $isConfirmingExit, titleVisibility: .visible) {
                        Button("Descartar cambios", role: .destructive) { dismiss() }
                    }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Deshacer", systemImage: "arrow.uturn.backward") { model.undo() }.disabled(!model.canUndo)
                    Button("Rehacer", systemImage: "arrow.uturn.forward") { model.redo() }.disabled(!model.canRedo)
                    Button("Guardar") { isSaving = true }
                        .fontWeight(.semibold)
                        .disabled(model.clip == nil || model.processingProgress != nil)
                }
            }
        }
        .interactiveDismissDisabled()
        .task { await model.runPreview() }
        .onDisappear { model.stop() }
        .onChange(of: model.tool) { _, tool in
            model.brush = nil
            // Fuera de «Texto», los gestos del lienzo mueven la imagen.
            if tool != .text { model.selectedText = nil }
        }
        .errorAlert($model.errorMessage)
        .sheet(isPresented: $isSaving) {
            SaveSheet(model: model, preferredPack: preferredPack) { packID in
                isSaving = false
                dismiss()
                onSaved(packID)
            }
        }
    }

    private var canvas: some View {
        StickerCanvas(model: model)
            .background {
                switch previewBackground {
                case .transparent: Checkerboard()
                case .light: Color(red: 0.94, green: 0.92, blue: 0.88)
                case .dark: Color(red: 0.05, green: 0.08, blue: 0.10)
                }
            }
            .clipShape(.rect(cornerRadius: 20))
            .overlay {
                if let progress = model.processingProgress {
                    processingBadge(progress)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
            .frame(maxWidth: 480)
    }

    private func processingBadge(_ progress: Double) -> some View {
        VStack(spacing: 8) {
            ProgressView(value: progress)
            Text(model.document.background.mode == .keep ? "Leyendo el video" : "Quitando el fondo")
                .font(.footnote)
        }
        .frame(width: 160)
        .padding(14)
        .background(.regularMaterial, in: .rect(cornerRadius: 14))
        .allowsHitTesting(false)
    }

    private var transport: some View {
        HStack {
            Button(model.isPlaying ? "Pausar" : "Reproducir", systemImage: model.isPlaying ? "pause.fill" : "play.fill") {
                model.isPlaying.toggle()
            }
            .labelStyle(.iconOnly)
            .frame(width: 44, height: 36)
            Spacer()
            if let plan = model.clip?.plan {
                Text("\(plan.duration.formatted(.number.precision(.fractionLength(1)))) s · \(plan.order.count) fotogramas")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer()
            Menu {
                Picker("Ver sobre", selection: $previewBackground) {
                    ForEach(PreviewBackground.allCases, id: \.self) { Text($0.label) }
                }
            } label: {
                Image(systemName: "circle.lefthalf.filled").frame(width: 44, height: 36)
            }
            .accessibilityLabel("Fondo de la vista previa")
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }

    @ViewBuilder
    private var panel: some View {
        switch model.tool {
        case .clip: ClipPanel(model: model)
        case .background: BackgroundPanel(model: model)
        case .text: TextPanel(model: model)
        case .style: StylePanel(model: model)
        }
    }

    private var toolBar: some View {
        HStack(spacing: 0) {
            toolButton(.clip, model.source.kind.isStill ? "Duración" : "Clip", "timeline.selection")
            if model.source.kind != .none {
                toolButton(.background, "Fondo", "person.and.background.dotted")
            }
            toolButton(.text, "Texto", "textformat")
            if model.source.kind != .none {
                toolButton(.style, "Estilo", "wand.and.stars")
            }
        }
        .padding(.top, 6)
        .background(.bar)
    }

    private func toolButton(_ tool: EditorModel.Tool, _ title: String, _ symbol: String) -> some View {
        Button { model.tool = tool } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.title3).frame(height: 24)
                Text(title).font(.caption)
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(.rect)
            .foregroundStyle(model.tool == tool ? Color.accentColor : Color.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(model.tool == tool ? .isSelected : [])
    }
}
