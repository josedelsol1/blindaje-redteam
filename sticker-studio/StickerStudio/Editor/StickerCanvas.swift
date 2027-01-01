import StickerCore
import SwiftUI

/// Vista previa manipulable: arrastrar mueve, pellizcar escala y girar rota el
/// texto seleccionado o, si no hay ninguno, la imagen.
struct StickerCanvas: View {
    let model: EditorModel

    @State private var dragBase: UnitPoint2D?
    @State private var scaleBase: Double?
    @State private var rotationBase: Double?
    @State private var strokePoints: [UnitPoint2D] = []

    var body: some View {
        GeometryReader { proxy in
            let side = proxy.size.width
            ZStack {
                if let image = model.previewImage {
                    Image(decorative: image, scale: 1).resizable()
                }
                if let index = model.selectedTextIndex, model.tool == .text {
                    selectionBox(model.document.texts[index], side: side)
                }
                if let brush = model.brush {
                    strokePreview(brush, side: side)
                }
            }
            .frame(width: side, height: side)
            .contentShape(.rect)
            .gesture(brushGesture(side: side), including: model.brush == nil ? .subviews : .all)
            .gesture(transformGesture(side: side), including: model.brush == nil ? .all : .subviews)
            .simultaneousGesture(tapGesture(side: side), including: model.brush == nil ? .all : .subviews)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel("Vista previa del sticker")
        .accessibilityValue(model.document.texts.map(\.text).joined(separator: ", "))
    }

    // MARK: - Mover, escalar y girar

    private func tapGesture(side: CGFloat) -> some Gesture {
        SpatialTapGesture().onEnded { value in
            select(at: UnitPoint2D(value.location.x / side, value.location.y / side))
        }
    }

    private func select(at point: UnitPoint2D) {
        // La última capa es la que está encima.
        let hit = model.document.texts.last { TextRenderer.contains(point, layer: $0) }
        model.selectedText = hit?.id
        if hit != nil { model.tool = .text }
    }

    private func transformGesture(side: CGFloat) -> some Gesture {
        let drag = DragGesture(minimumDistance: 4)
            .onChanged { value in
                if dragBase == nil {
                    let start = UnitPoint2D(value.startLocation.x / side, value.startLocation.y / side)
                    if model.document.texts.contains(where: { TextRenderer.contains(start, layer: $0) }) { select(at: start) }
                    dragBase = position
                }
                guard let base = dragBase else { return }
                position = UnitPoint2D(
                    snapped(base.x + value.translation.width / side),
                    snapped(base.y + value.translation.height / side)
                )
            }
            .onEnded { _ in dragBase = nil }
        let magnify = MagnifyGesture()
            .onChanged { value in
                let base = scaleBase ?? scale
                scaleBase = base
                scale = base * value.magnification
            }
            .onEnded { _ in scaleBase = nil }
        let rotate = RotateGesture()
            .onChanged { value in
                let base = rotationBase ?? rotation
                rotationBase = base
                let angle = base + value.rotation.radians
                // Se endereza solo cerca de la horizontal.
                rotation = abs(angle) < 0.06 ? 0 : angle
            }
            .onEnded { _ in rotationBase = nil }
        return drag.simultaneously(with: magnify).simultaneously(with: rotate)
    }

    private func snapped(_ value: Double) -> Double {
        abs(value - 0.5) < 0.012 ? 0.5 : min(max(value, -0.2), 1.2)
    }

    private var position: UnitPoint2D {
        get { model.selectedTextIndex.map { model.document.texts[$0].position } ?? model.document.placement.center }
        nonmutating set {
            if let index = model.selectedTextIndex {
                model.document.texts[index].position = newValue
            } else {
                model.document.placement.center = newValue
            }
        }
    }

    private var scale: Double {
        get { model.selectedTextIndex.map { model.document.texts[$0].fontSize } ?? model.document.placement.scale }
        nonmutating set {
            if let index = model.selectedTextIndex {
                let range = TextLayer.fontSizeRange
                model.document.texts[index].fontSize = min(max(newValue, range.lowerBound), range.upperBound)
            } else {
                let range = Placement.scaleRange
                model.document.placement.scale = min(max(newValue, range.lowerBound), range.upperBound)
            }
        }
    }

    private var rotation: Double {
        get { model.selectedTextIndex.map { model.document.texts[$0].rotation } ?? model.document.placement.rotation }
        nonmutating set {
            if let index = model.selectedTextIndex {
                model.document.texts[index].rotation = newValue
            } else {
                model.document.placement.rotation = newValue
            }
        }
    }

    private func selectionBox(_ layer: TextLayer, side: CGFloat) -> some View {
        let size = TextRenderer.boxSize(of: layer)
        let factor = side / CGFloat(WhatsAppLimits.canvasSize)
        return RoundedRectangle(cornerRadius: 6)
            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            .frame(width: size.width * factor + 12, height: size.height * factor + 12)
            .rotationEffect(.radians(layer.rotation))
            .position(x: layer.position.x * side, y: layer.position.y * side)
            .allowsHitTesting(false)
    }

    // MARK: - Pincel

    private func brushGesture(side: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { strokePoints.append(UnitPoint2D($0.location.x / side, $0.location.y / side)) }
            .onEnded { _ in
                model.addStroke(canvasPoints: strokePoints)
                strokePoints = []
            }
    }

    private func strokePreview(_ brush: BrushStroke.Mode, side: CGFloat) -> some View {
        Path { path in
            guard let first = strokePoints.first else { return }
            path.move(to: CGPoint(x: first.x * side, y: first.y * side))
            for point in strokePoints { path.addLine(to: CGPoint(x: point.x * side, y: point.y * side)) }
        }
        .stroke(
            (brush == .erase ? Color.red : Color.green).opacity(0.5),
            style: StrokeStyle(lineWidth: model.brushWidth * side, lineCap: .round, lineJoin: .round)
        )
        .allowsHitTesting(false)
    }
}
