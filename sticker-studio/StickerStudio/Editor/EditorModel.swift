import CoreGraphics
import Foundation
import Observation
import StickerCore

@MainActor
@Observable
final class EditorModel: Identifiable {
    enum Tool: Hashable { case clip, background, text, style }

    nonisolated let id: UUID
    let source: MediaSource
    let isNew: Bool

    var document: StickerDocument {
        didSet {
            guard document != oldValue else { return }
            recordUndo(oldValue)
            if ProcessingKey(document) != ProcessingKey(oldValue) { scheduleProcessing() }
        }
    }

    var tool: Tool
    var selectedText: UUID?
    var brush: BrushStroke.Mode?
    var brushWidth = 0.08
    var isPlaying = true

    private(set) var clip: ProcessedClip?
    private(set) var previewImage: CGImage?
    /// Avance del recorte; `nil` cuando no hay nada en curso.
    private(set) var processingProgress: Double?
    var errorMessage: String?

    private let pipeline: ClipPipeline
    private var processing: Task<Void, Never>?
    private var clipVersion = 0

    private var undoStack: [StickerDocument] = []
    private var redoStack: [StickerDocument] = []
    private var lastChange = Date.distantPast
    private var isRestoring = false

    init(source: MediaSource, id: UUID = UUID(), document saved: StickerDocument? = nil) {
        self.source = source
        self.id = id
        isNew = saved == nil
        pipeline = ClipPipeline(source: source)
        if let saved {
            document = saved
        } else {
            var new = StickerDocument(mediaKind: source.kind)
            new.clip.end = min(3, source.duration)
            if source.kind == .none {
                var text = TextLayer(text: "¡Hola!")
                text.position = .center
                text.fontSize = 120
                text.animation.kind = .bounce
                new.texts = [text]
            }
            document = new
        }
        tool = source.kind == .none ? .text : .clip
        if source.kind == .none, saved == nil { selectedText = document.texts.first?.id }
        scheduleProcessing(delay: .zero)
    }

    var selectedTextIndex: Int? {
        document.texts.firstIndex { $0.id == selectedText }
    }

    // MARK: - Procesado del video

    private func scheduleProcessing(delay: Duration = .milliseconds(350)) {
        processing?.cancel()
        processingProgress = processingProgress ?? 0
        let document = document
        processing = Task { [weak self, pipeline] in
            do {
                try await Task.sleep(for: delay)
                let result = try await pipeline.process(document) { value in
                    Task { @MainActor [weak self] in
                        guard let self, self.processingProgress != nil else { return }
                        self.processingProgress = value
                    }
                }
                try Task.checkCancellation()
                self?.finish(result)
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                self?.processingProgress = nil
                self?.errorMessage = Self.describe(error, mode: document.background.mode)
            }
        }
    }

    private func finish(_ result: ProcessedClip) {
        clip = result
        clipVersion += 1
        processingProgress = nil
        if result.subjectNotFound {
            errorMessage = document.background.mode == .person
                ? "No encontré personas en el video. Prueba con «Sujeto» o «Color»."
                : "No encontré un sujeto claro. Prueba con «Persona» o «Color», o usa el borrador."
        }
    }

    private static func describe(_ error: Error, mode: BackgroundMode) -> String {
        #if targetEnvironment(simulator)
        if mode == .subject || mode == .person {
            return "El recorte automático necesita un iPhone real; en el simulador usa «Color»."
        }
        #endif
        return error.localizedDescription
    }

    func stop() {
        processing?.cancel()
    }

    // MARK: - Vista previa

    private struct PreviewKey: Equatable {
        let position: Int
        let version: Int
        let document: StickerDocument
    }

    /// Redibuja solo cuando cambia el fotograma o el documento.
    func runPreview() async {
        var shown: PreviewKey?
        var elapsed = 0.0
        var lastTick = Date.now
        while !Task.isCancelled {
            let now = Date.now
            if isPlaying { elapsed += now.timeIntervalSince(lastTick) * 1000 }
            lastTick = now
            if let clip {
                let position = Int(elapsed / Double(clip.plan.frameDurationMS)) % clip.plan.order.count
                let key = PreviewKey(position: position, version: clipVersion, document: document)
                if key != shown {
                    shown = key
                    let document = document
                    previewImage = await Task.detached(priority: .userInitiated) {
                        StickerRenderer.render(document, clip: clip, position: position)?.makeImage()
                    }.value
                }
            }
            try? await Task.sleep(for: .milliseconds(12))
        }
    }

    // MARK: - Exportar

    func export(onProgress: @escaping @Sendable (ExportStep) -> Void) async throws -> ExportedSticker {
        await processing?.value
        guard let clip else { throw MediaError.noFrames }
        let document = document
        return try await Task.detached(priority: .userInitiated) {
            try StickerRenderer.export(document, clip: clip, onProgress: onProgress)
        }.value
    }

    // MARK: - Acciones

    func addText(_ text: String, isEmoji: Bool = false) {
        var layer = TextLayer(text: text)
        if isEmoji {
            layer.fontSize = 130
            layer.strokeWidth = 0
            layer.position = UnitPoint2D(0.75, 0.25)
        }
        document.texts.append(layer)
        selectedText = layer.id
        tool = .text
    }

    func duplicateSelectedText() {
        guard let index = selectedTextIndex else { return }
        var copy = document.texts[index]
        copy.id = UUID()
        copy.position.x = min(copy.position.x + 0.05, 1)
        copy.position.y = min(copy.position.y + 0.05, 1)
        document.texts.append(copy)
        selectedText = copy.id
    }

    func deleteSelectedText() {
        document.texts.removeAll { $0.id == selectedText }
        selectedText = nil
    }

    func bringSelectedTextToFront() {
        guard let index = selectedTextIndex else { return }
        document.texts.append(document.texts.remove(at: index))
    }

    func detectBackgroundColor() {
        let source = source, time = document.clip.start
        Task {
            var color: RGBAColor?
            try? await source.forEachFrame(at: [time], maxSide: 256) { _, image in
                color = BackgroundRemover.detectBackgroundColor(in: image)
            }
            if let color { document.background.keyColor = color }
        }
    }

    /// Tamaño en píxeles de los fotogramas; lo usa el pincel.
    var imageSize: CGSize? {
        clip?.frames.first.map { CGSize(width: $0.width, height: $0.height) }
    }

    func addStroke(canvasPoints: [UnitPoint2D]) {
        guard let brush, let size = imageSize, !canvasPoints.isEmpty else { return }
        let placement = document.placement
        let points = canvasPoints.map { placement.imagePoint(fromCanvas: $0, imageWidth: size.width, imageHeight: size.height) }
        // `scale` relaciona el lado mayor de la imagen con el lienzo.
        document.strokes.append(BrushStroke(mode: brush, points: points, width: brushWidth / placement.scale))
    }

    // MARK: - Deshacer

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    /// Los cambios seguidos (arrastrar, mover un control) cuentan como uno solo.
    private func recordUndo(_ previous: StickerDocument) {
        guard !isRestoring else { return }
        let now = Date.now
        if now.timeIntervalSince(lastChange) > 0.6 || undoStack.isEmpty {
            undoStack.append(previous)
            if undoStack.count > 60 { undoStack.removeFirst() }
        }
        lastChange = now
        redoStack = []
    }

    func undo() {
        guard let target = undoStack.popLast() else { return }
        redoStack.append(document)
        restore(target)
    }

    func redo() {
        guard let target = redoStack.popLast() else { return }
        undoStack.append(document)
        restore(target)
    }

    private func restore(_ target: StickerDocument) {
        isRestoring = true
        document = target
        isRestoring = false
        lastChange = .distantPast
        if selectedTextIndex == nil { selectedText = nil }
    }
}
