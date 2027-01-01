import StickerCore
import SwiftUI

struct TextPanel: View {
    @Bindable var model: EditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 8) {
                Button("Texto", systemImage: "plus") { model.addText("Texto") }
                Button("Emoji", systemImage: "face.smiling") { model.addText("😂", isEmoji: true) }
                Spacer()
                if model.selectedTextIndex != nil { layerMenu }
            }
            .buttonStyle(.bordered)

            if let index = model.selectedTextIndex {
                TextLayerEditor(layer: layer(at: index))
                    .id(model.selectedText)
            } else if model.document.texts.isEmpty {
                Text("Agrega un texto o un emoji. Luego arrástralo, pellízcalo y gíralo sobre la vista previa.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.document.texts) { layer in
                    Button { model.selectedText = layer.id } label: {
                        HStack {
                            Text(layer.text.isEmpty ? "Vacío" : layer.text).lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// Busca por identidad: el índice puede quedar viejo al deshacer o eliminar.
    private func layer(at index: Int) -> Binding<TextLayer> {
        let current = model.document.texts[index]
        return Binding(
            get: { model.document.texts.first { $0.id == current.id } ?? current },
            set: { value in
                guard let position = model.document.texts.firstIndex(where: { $0.id == current.id }) else { return }
                model.document.texts[position] = value
            }
        )
    }

    private var layerMenu: some View {
        HStack(spacing: 8) {
            Menu {
                Button("Duplicar", systemImage: "plus.square.on.square") { model.duplicateSelectedText() }
                Button("Traer al frente", systemImage: "square.3.layers.3d.top.filled") { model.bringSelectedTextToFront() }
                Button("Ver todas las capas", systemImage: "list.bullet") { model.selectedText = nil }
            } label: {
                Label("Más", systemImage: "ellipsis").frame(height: 22)
            }
            Button("Eliminar", systemImage: "trash", role: .destructive) { model.deleteSelectedText() }
        }
        .labelStyle(.iconOnly)
    }
}

private struct TextLayerEditor: View {
    @Binding var layer: TextLayer

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            TextField("Escribe aquí", text: $layer.text, axis: .vertical)
                .font(.title3)
                .padding(12)
                .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 12))

            OptionChips(
                options: StickerFont.all.map(\.id), selection: $layer.fontID,
                label: { StickerFont.named($0).name },
                font: { Font(StickerFont.named($0).uiFont(size: 16)) }
            )

            ColorPicker("Color", selection: $layer.color.swiftUI)
            LabeledSlider(title: "Tamaño", value: $layer.fontSize, range: TextLayer.fontSizeRange) { "\(Int($0))" }

            LabeledSlider(title: "Borde", value: $layer.strokeWidth, range: 0...20, step: 1) { "\(Int($0)) px" }
            if layer.strokeWidth > 0 {
                ColorPicker("Color del borde", selection: $layer.strokeColor.swiftUI)
            }

            Toggle("Fondo", isOn: hasBackground)
            if layer.backgroundColor != nil {
                ColorPicker("Color del fondo", selection: background.swiftUI)
            }
            Toggle("Sombra", isOn: $layer.hasShadow)

            // `$layer.animation` sería el método `Binding.animation(_:)` de SwiftUI.
            AnimationControls(animation: $layer[dynamicMember: \.animation], kinds: AnimationKind.allCases)

            VStack(alignment: .leading, spacing: 6) {
                Text("Cuándo se ve").font(.subheadline)
                RangeSlider(
                    lower: $layer.visibleFrom, upper: $layer.visibleTo, bounds: 0...1, minSpan: 0.1,
                    format: { $0.formatted(.percent.precision(.fractionLength(0))) }
                )
                .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 8))
                if layer.visibleFrom > 0 {
                    Text("WhatsApp muestra el primer fotograma cuando el sticker está quieto: este texto no se verá ahí.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var hasBackground: Binding<Bool> {
        Binding(get: { layer.backgroundColor != nil }, set: { layer.backgroundColor = $0 ? .black : nil })
    }

    private var background: Binding<RGBAColor> {
        Binding(get: { layer.backgroundColor ?? .black }, set: { layer.backgroundColor = $0 })
    }
}

struct AnimationControls: View {
    @Binding var animation: LayerAnimation
    let kinds: [AnimationKind]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Animación").font(.headline)
            OptionChips(options: kinds, selection: $animation.kind, label: \.label, symbol: \.symbol)
            if animation.kind != .none, animation.kind != .typewriter {
                LabeledSlider(title: "Ritmo", value: $animation.speed, range: 0.25...3, step: 0.25) {
                    "×\($0.formatted(.number.precision(.fractionLength(0...2))))"
                }
            }
            if [.pulse, .bounce, .shake, .wobble, .float].contains(animation.kind) {
                LabeledSlider(title: "Intensidad", value: $animation.intensity, range: 0.25...2.5) {
                    $0.formatted(.percent.precision(.fractionLength(0)))
                }
            }
        }
    }
}
