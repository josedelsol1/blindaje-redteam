import AVFoundation
import StickerCore
import SwiftUI
import XCTest
@testable import StickerStudio

/// Recorre el camino completo: video → sin fondo → texto → WebP → paquete.
final class StickerStudioTests: XCTestCase {
    private static let size = CGSize(width: 480, height: 640)

    /// Un disco rojo que se mueve sobre una pantalla verde.
    private func makeVideo() async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Self.size.width, AVVideoHeightKey: Self.size.height,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Self.size.width, kCVPixelBufferHeightKey as String: Self.size.height,
        ])
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<60 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var created: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, try XCTUnwrap(adaptor.pixelBufferPool), &created)
            let buffer = try XCTUnwrap(created)
            CVPixelBufferLockBaseAddress(buffer, [])
            let context = try XCTUnwrap(CGContext(
                data: CVPixelBufferGetBaseAddress(buffer), width: 480, height: 640, bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ))
            context.setFillColor(red: 0, green: 0.8, blue: 0.2, alpha: 1)
            context.fill(CGRect(origin: .zero, size: Self.size))
            context.setFillColor(red: 0.9, green: 0.2, blue: 0.2, alpha: 1)
            context.fillEllipse(in: CGRect(x: 120 + 40 * sin(Double(frame) / 8), y: 200, width: 240, height: 240))
            CVPixelBufferUnlockBaseAddress(buffer, [])
            XCTAssertTrue(adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
        return url
    }

    private func greenScreenDocument(duration: Double) -> StickerDocument {
        var document = StickerDocument(mediaKind: .video)
        document.clip.end = duration
        document.background.mode = .color
        return document
    }

    /// (r, g, b, a) en coordenadas del lienzo, origen arriba a la izquierda.
    private func pixel(_ context: CGContext, _ x: Int, _ y: Int) -> [UInt8] {
        let data = context.data!.assumingMemoryBound(to: UInt8.self)
        let offset = y * context.bytesPerRow + x * 4
        return (0..<4).map { data[offset + $0] }
    }

    @MainActor
    func testVideoBecomesWhatsAppSticker() async throws {
        let url = try await makeVideo()
        let source = try await MediaSource.load(url: url)
        XCTAssertEqual(source.kind, .video)
        XCTAssertEqual(source.duration, 2, accuracy: 0.1)

        var document = greenScreenDocument(duration: source.duration)
        document.outline.isEnabled = true
        var text = TextLayer(text: "¡Hola!")
        text.animation.kind = .wobble
        document.texts = [text]

        let clip = try await ClipPipeline(source: source).process(document) { _ in }
        XCTAssertEqual(clip.frames.count, clip.plan.sourceTimes.count)
        let context = try XCTUnwrap(StickerRenderer.render(document, clip: clip, position: 0))
        XCTAssertEqual(pixel(context, 90, 30)[3], 0, "el fondo verde debe quedar transparente")
        let center = pixel(context, 256, 256)
        XCTAssertEqual(center[3], 255)
        XCTAssertGreaterThan(center[0], 180)
        XCTAssertLessThan(center[1], 110)

        let exported = try StickerRenderer.export(document, clip: clip) { _ in }
        try WebPInfo(data: exported.webp).validateForWhatsApp()

        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let library = LibraryModel(root: root)
        let pack = try library.createPack(name: "Prueba", publisher: "Yo")
        let id = UUID()
        try library.save(exported, id: id, document: document, source: source.url, emojis: ["😀"], packID: pack.id)
        try library.save(exported, id: id, document: document, source: library.files.sourceURL(for: id), emojis: ["🎉"], packID: pack.id)
        let reloaded = LibraryModel(root: root)
        XCTAssertEqual(reloaded.packs.first?.stickers.map(\.id), [id])
        XCTAssertEqual(reloaded.packs.first?.stickers.first?.emojis, ["🎉"])
        XCTAssertEqual(try reloaded.files.loadDocument(for: id), document)
    }

    func testEraserRemovesTheSamePartOfEveryFrame() async throws {
        let source = try await MediaSource.load(url: makeVideo())
        var document = greenScreenDocument(duration: 1)
        // Borra la mitad de arriba del disco.
        document.strokes = [BrushStroke(mode: .erase, points: [UnitPoint2D(0, 0.35), UnitPoint2D(1, 0.35)], width: 0.28)]
        let clip = try await ClipPipeline(source: source).process(document) { _ in }
        for position in [0, clip.plan.order.count - 1] {
            let context = try XCTUnwrap(StickerRenderer.render(document, clip: clip, position: position))
            XCTAssertEqual(pixel(context, 256, 190)[3], 0)
            XCTAssertEqual(pixel(context, 256, 310)[3], 255)
        }
    }

    func testTextIsDrawnWhereItIsPlaced() async throws {
        var document = StickerDocument(mediaKind: .none)
        var text = TextLayer(text: "M")
        text.fontSize = 120
        text.position = UnitPoint2D(0.25, 0.8)
        text.strokeWidth = 0
        text.backgroundColor = .black
        document.texts = [text]
        let clip = try await ClipPipeline(source: .empty).process(document) { _ in }
        let context = try XCTUnwrap(StickerRenderer.render(document, clip: clip, position: 0))
        XCTAssertEqual(pixel(context, 128, 350)[3], 255, "el fondo del texto rodea su posición")
        XCTAssertEqual(pixel(context, 128, 100)[3], 0)
        XCTAssertEqual(pixel(context, 400, 410)[3], 0)
        XCTAssertTrue(TextRenderer.contains(text.position, layer: text))
        XCTAssertFalse(TextRenderer.contains(.init(0.8, 0.2), layer: text))
    }

    @MainActor
    func testUndoGroupsContinuousChanges() async throws {
        let model = EditorModel(source: .empty)
        let original = model.document
        for value in stride(from: 0.1, through: 0.4, by: 0.1) { model.document.texts[0].position.x = value }
        XCTAssertTrue(model.canUndo)
        model.undo()
        XCTAssertEqual(model.document, original)
        model.redo()
        XCTAssertEqual(model.document.texts[0].position.x, 0.4, accuracy: 0.001)
    }

    func testEmojiFilter() {
        XCTAssertEqual("hola 😂1❤️👨‍👩‍👧".emojis, ["😂", "❤️", "👨‍👩‍👧"])
    }

    /// Capturas de las pantallas principales, adjuntas al resultado de la prueba.
    @MainActor
    func testScreens() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let library = LibraryModel(root: root)
        try await capture(HomeView().environment(library), name: "1-inicio")

        let source = try await MediaSource.load(url: makeVideo())
        var document = greenScreenDocument(duration: source.duration)
        document.outline.isEnabled = true
        document.texts = [TextLayer(text: "¡Hola!")]
        let model = EditorModel(source: source, document: document)
        // Al cerrar la ventana de cada captura el editor cancela lo que esté procesando.
        for _ in 0..<600 where model.clip == nil { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertNotNil(model.clip)
        let editor = EditorView(model: model, preferredPack: nil) { _ in }.environment(library)
        for (tool, name) in [(EditorModel.Tool.clip, "clip"), (.background, "fondo"), (.text, "texto"), (.style, "estilo")] {
            model.tool = tool
            if tool == .text { model.selectedText = model.document.texts[0].id }
            try await capture(editor, name: "2-editor-\(name)")
        }
        XCTAssertNotNil(model.previewImage)

        let exported = try await model.export { _ in }
        let pack = try library.createPack(name: "Mi familia", publisher: "Ana")
        for _ in 0..<3 {
            try library.save(exported, id: UUID(), document: document, source: nil, emojis: ["👋"], packID: pack.id)
        }
        try await capture(HomeView().environment(library), name: "3-paquetes")
        try await capture(NavigationStack { PackView(packID: pack.id) }.environment(library), name: "4-paquete")
    }

    @MainActor
    private func capture(_ view: some View, name: String) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        try await Task.sleep(for: .seconds(3))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        window.isHidden = true
    }
}
