import StickerCore
import SwiftUI

struct ClipPanel: View {
    @Bindable var model: EditorModel
    @State private var filmstrip: [CGImage] = []

    private func seconds(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(1)))) s"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if model.source.kind.isStill {
                LabeledSlider(title: "Duración", value: $model.document.clip.stillDuration, range: 0.5...6, step: 0.5, format: seconds)
                if model.source.kind == .photo {
                    Text("WhatsApp necesita movimiento: elige una animación para la foto en «Estilo» o para un texto.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                trimmer
                Picker("Reproducción", selection: $model.document.clip.loop) {
                    ForEach(LoopMode.allCases, id: \.self) { Text($0.label) }
                }
                .pickerStyle(.segmented)
                LabeledSlider(title: "Velocidad", value: $model.document.clip.speed, range: 0.25...3, step: 0.25) {
                    "×\($0.formatted(.number.precision(.fractionLength(0...2))))"
                }
            }
            LabeledSlider(title: "Fluidez", value: framesPerSecond, range: 6...20, step: 1) {
                "\(Int($0)) por segundo"
            }
            Text("Menos fotogramas dejan más calidad en cada uno: el sticker no puede pasar de 500 KB.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .onChange(of: FramePlan.maxSourceSpan(clip: model.document.clip)) { _, span in
            // Al bajar la velocidad o pasar a boomerang cabe menos video.
            if model.document.clip.end - model.document.clip.start > span {
                model.document.clip.end = model.document.clip.start + span
            }
        }
    }

    private var framesPerSecond: Binding<Double> {
        Binding(
            get: { Double(model.document.clip.framesPerSecond) },
            set: { model.document.clip.framesPerSecond = Int($0) }
        )
    }

    private var trimmer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Tramo del video")
                Spacer()
                Text("\(seconds(model.document.clip.start)) – \(seconds(model.document.clip.end))")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .font(.subheadline)
            RangeSlider(
                lower: $model.document.clip.start, upper: $model.document.clip.end,
                bounds: 0...max(model.source.duration, 0.1),
                minSpan: min(0.3, model.source.duration),
                maxSpan: FramePlan.maxSourceSpan(clip: model.document.clip),
                height: 52, format: seconds
            )
            .background {
                HStack(spacing: 0) {
                    ForEach(filmstrip.indices, id: \.self) { index in
                        Color.clear.overlay {
                            Image(decorative: filmstrip[index], scale: 1).resizable().scaledToFill()
                        }
                        .clipped()
                    }
                }
                .background(Color(.tertiarySystemFill))
                .clipShape(.rect(cornerRadius: 8))
            }
        }
        .task {
            guard filmstrip.isEmpty else { return }
            let count = 8
            let times = (0..<count).map { (Double($0) + 0.5) / Double(count) * model.source.duration }
            try? await model.source.forEachFrame(at: times, maxSide: 120) { _, image in filmstrip.append(image) }
        }
    }
}
