import StickerCore
import SwiftUI

struct BackgroundPanel: View {
    @Bindable var model: EditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Picker("Fondo", selection: $model.document.background.mode) {
                    ForEach(BackgroundMode.allCases, id: \.self) { Text($0.label) }
                }
                .pickerStyle(.segmented)
                Text(model.document.background.mode.help).font(.footnote).foregroundStyle(.secondary)
            }

            if model.document.background.mode == .color {
                HStack {
                    ColorPicker("Color a borrar", selection: $model.document.background.keyColor.swiftUI, supportsOpacity: false)
                    Button("Detectar") { model.detectBackgroundColor() }.buttonStyle(.bordered)
                }
                LabeledSlider(title: "Tolerancia", value: $model.document.background.tolerance, range: 0.05...0.8) {
                    $0.formatted(.percent.precision(.fractionLength(0)))
                }
            }

            if model.document.background.mode != .keep {
                LabeledSlider(title: "Recortar borde", value: edgeShrink, range: 0...8, step: 1) { "\(Int($0)) px" }
            }

            brushControls
        }
        .onChange(of: model.document.background.mode) { _, mode in
            // La primera vez, el color más probable es el de las esquinas.
            if mode == .color, model.document.background.keyColor == .chromaGreen { model.detectBackgroundColor() }
        }
    }

    private var edgeShrink: Binding<Double> {
        Binding(
            get: { Double(model.document.background.edgeShrink) },
            set: { model.document.background.edgeShrink = Int($0) }
        )
    }

    private var brushControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Retocar a mano").font(.headline)
            HStack(spacing: 8) {
                brushButton(.erase, "Borrar", "eraser")
                brushButton(.restore, "Recuperar", "paintbrush.pointed")
                Spacer()
                if !model.document.strokes.isEmpty {
                    Button("Quitar retoques") { model.document.strokes = [] }.font(.subheadline)
                }
            }
            if model.brush != nil {
                LabeledSlider(title: "Grosor", value: $model.brushWidth, range: 0.02...0.25) {
                    $0.formatted(.percent.precision(.fractionLength(0)))
                }
            }
            Text(model.brush == nil
                ? "El retoque se aplica a todos los fotogramas."
                : "Pinta sobre la vista previa. Toca el botón otra vez para terminar.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func brushButton(_ mode: BrushStroke.Mode, _ title: String, _ symbol: String) -> some View {
        let isActive = model.brush == mode
        return Button(title, systemImage: symbol) { model.brush = isActive ? nil : mode }
            .buttonStyle(.bordered)
            .tint(isActive ? .accentColor : .secondary)
            .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
