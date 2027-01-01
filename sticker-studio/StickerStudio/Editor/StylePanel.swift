import StickerCore
import SwiftUI

struct StylePanel: View {
    @Bindable var model: EditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Toggle("Contorno de sticker", isOn: $model.document.outline.isEnabled)
            if model.document.outline.isEnabled {
                ColorPicker("Color del contorno", selection: $model.document.outline.color.swiftUI, supportsOpacity: false)
                LabeledSlider(title: "Grosor", value: $model.document.outline.width, range: 2...20, step: 1) { "\(Int($0)) px" }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Forma").font(.subheadline)
                Picker("Forma", selection: $model.document.shape) {
                    ForEach(CanvasShape.allCases, id: \.self) { Text($0.label) }
                }
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Encuadre").font(.subheadline)
                HStack(spacing: 8) {
                    Button("Ver completo") { model.document.placement = Placement() }
                    Button("Llenar") {
                        guard let size = model.imageSize else { return }
                        var placement = Placement()
                        placement.scale = Placement.fillScale(imageWidth: size.width, imageHeight: size.height)
                        model.document.placement = placement
                    }
                }
                .buttonStyle(.bordered)
                Text("También puedes arrastrar, pellizcar y girar la imagen sobre la vista previa.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            AnimationControls(animation: $model.document.mediaAnimation, kinds: AnimationKind.allCases.filter { !$0.isTextOnly })
        }
    }
}
