import XCTest
@testable import StickerCore

final class FramePlanTests: XCTestCase {
    private func clip(_ start: Double, _ end: Double, fps: Int = 10, speed: Double = 1, loop: LoopMode = .normal) -> ClipSettings {
        var clip = ClipSettings()
        clip.start = start
        clip.end = end
        clip.framesPerSecond = fps
        clip.speed = speed
        clip.loop = loop
        return clip
    }

    func testNormalClip() {
        let plan = FramePlan(mediaKind: .video, clip: clip(1, 3), sourceDuration: 5)
        XCTAssertEqual(plan.order, Array(0..<20))
        XCTAssertEqual(plan.sourceTimes.first, 1)
        XCTAssertEqual(plan.sourceTimes.last!, 2.9, accuracy: 0.001)
        XCTAssertEqual(plan.duration, 2, accuracy: 0.001)
    }

    func testDoubleSpeedHalvesDuration() {
        let plan = FramePlan(mediaKind: .video, clip: clip(0, 4, speed: 2), sourceDuration: 5)
        XCTAssertEqual(plan.duration, 2, accuracy: 0.001)
        XCTAssertEqual(plan.sourceTimes.last!, 3.8, accuracy: 0.001)
    }

    func testBoomerangDoesNotRepeatTheTurningFrames() {
        let plan = FramePlan(mediaKind: .video, clip: clip(0, 0.4, loop: .boomerang), sourceDuration: 1)
        XCTAssertEqual(plan.order, [0, 1, 2, 3, 2, 1])
    }

    func testAlwaysWithinWhatsAppLimits() {
        for kind in [MediaKind.video, .animatedImage, .photo, .none] {
            for loop in LoopMode.allCases {
                for fps in [1, 8, 15, 24, 60] {
                    for speed in [0.25, 1, 3] {
                        for (start, end) in [(0.0, 0.0), (0, 0.05), (0, 60), (59, 200), (30, 10)] {
                            var settings = clip(start, end, fps: fps, speed: speed, loop: loop)
                            settings.stillDuration = end
                            let plan = FramePlan(mediaKind: kind, clip: settings, sourceDuration: 60)
                            XCTAssertLessThanOrEqual(plan.durationMS, 10_000)
                            XCTAssertLessThanOrEqual(plan.order.count, FramePlan.maxFrames)
                            XCTAssertGreaterThanOrEqual(plan.order.count, 2)
                            XCTAssertTrue(plan.order.allSatisfy(plan.sourceTimes.indices.contains))
                            XCTAssertTrue(plan.sourceTimes.allSatisfy { (0...60).contains($0) })
                        }
                    }
                }
            }
        }
    }
}

final class AnimationTests: XCTestCase {
    func testFirstFrameIsComplete() {
        for kind in AnimationKind.allCases {
            let pose = LayerAnimation(kind: kind).pose(progress: 0, loopDuration: 3)
            XCTAssertEqual(pose.opacity, 1, "\(kind)")
            XCTAssertEqual(pose.visibleFraction, 1, "\(kind)")
            XCTAssertEqual(pose.scale, 1, accuracy: 1e-9, "\(kind)")
            XCTAssertEqual(pose.dx, 0, accuracy: 1e-9, "\(kind)")
            XCTAssertEqual(pose.dy, 0, accuracy: 1e-9, "\(kind)")
            XCTAssertEqual(pose.rotation, 0, accuracy: 1e-9, "\(kind)")
        }
    }

    func testLoopsWithoutJump() {
        for kind in AnimationKind.allCases where kind != .blink {
            for duration in [0.7, 2, 3.3, 10] {
                var animation = LayerAnimation(kind: kind)
                animation.speed = 1.3
                let end = animation.pose(progress: 1 - 1e-7, loopDuration: duration)
                XCTAssertEqual(end.scale, 1, accuracy: 1e-3, "\(kind)")
                XCTAssertEqual(end.dx, 0, accuracy: 1e-3, "\(kind)")
                XCTAssertEqual(end.dy, 0, accuracy: 1e-3, "\(kind)")
                XCTAssertEqual(sin(end.rotation), 0, accuracy: 1e-3, "\(kind)")
                XCTAssertEqual(end.visibleFraction, 1, accuracy: 1e-3, "\(kind)")
            }
        }
    }
}

final class PlacementTests: XCTestCase {
    func testCanvasPointMapsToImage() {
        var placement = Placement()
        // 16:9 centrada: el borde izquierdo del lienzo coincide con el de la imagen.
        var point = placement.imagePoint(fromCanvas: UnitPoint2D(0, 0.5), imageWidth: 1600, imageHeight: 900)
        XCTAssertEqual(point.x, 0, accuracy: 1e-9)
        XCTAssertEqual(point.y, 0.5, accuracy: 1e-9)

        // Girada 90° en sentido horario, lo de arriba en la imagen queda a la derecha.
        placement.rotation = .pi / 2
        point = placement.imagePoint(fromCanvas: UnitPoint2D(0.75, 0.5), imageWidth: 100, imageHeight: 100)
        XCTAssertEqual(point.x, 0.5, accuracy: 1e-9)
        XCTAssertEqual(point.y, 0.25, accuracy: 1e-9)
    }
}

final class MaskTests: XCTestCase {
    func testMedianRemovesSingleFrameFlicker() {
        let on = Mask(width: 2, height: 2, filledWith: 255)
        let off = Mask(width: 2, height: 2, filledWith: 0)
        XCTAssertEqual(Mask.stabilized([on, off, on, on]), [on, on, on, on])
        XCTAssertEqual(Mask.stabilized([off, off, on, on]), [off, off, on, on])
    }

    func testShrinkPullsEdgeInwards() {
        var mask = Mask(width: 20, height: 1, filledWith: 0)
        for x in 10..<20 { mask.pixels[x] = 255 }
        let shrunk = mask.shrunk(by: 2)
        XCTAssertEqual(shrunk.pixels[9], 0)
        XCTAssertLessThan(shrunk.pixels[10], 128)
        XCTAssertEqual(shrunk.pixels[13], 254, accuracy: 1)
        XCTAssertEqual(shrunk.pixels[19], 254, accuracy: 1)
    }

    func testChromaKey() {
        // verde de fondo, verde con sombra, piel, blanco
        let rgba: [UInt8] = [0, 204, 51, 255, 10, 170, 50, 255, 224, 172, 140, 255, 255, 255, 255, 255]
        let mask = rgba.withUnsafeBufferPointer {
            ChromaKey.mask(rgba: $0, width: 4, height: 1, key: .chromaGreen, tolerance: 0.3)
        }
        XCTAssertEqual(mask.pixels, [0, 0, 255, 255])
    }

    func testWhiteBackgroundKeepsDarkSubject() {
        let rgba: [UInt8] = [255, 255, 255, 255, 250, 250, 248, 255, 20, 20, 20, 255, 200, 30, 30, 255]
        let mask = rgba.withUnsafeBufferPointer {
            ChromaKey.mask(rgba: $0, width: 4, height: 1, key: .white, tolerance: 0.3)
        }
        XCTAssertEqual(mask.pixels, [0, 0, 255, 255])
    }
}

final class WebPTests: XCTestCase {
    private func store(frames: Int, draw: (_ frame: Int, _ x: Int, _ y: Int) -> (UInt8, UInt8, UInt8, UInt8)) throws -> FrameStore {
        let store = try FrameStore(width: 512, height: 512)
        var pixels = [UInt8](repeating: 0, count: 512 * 512 * 4)
        for frame in 0..<frames {
            for y in 0..<512 {
                for x in 0..<512 {
                    let (r, g, b, a) = draw(frame, x, y)
                    let i = (y * 512 + x) * 4
                    pixels[i] = r; pixels[i + 1] = g; pixels[i + 2] = b; pixels[i + 3] = a
                }
            }
            try pixels.withUnsafeBytes { try store.append(premultiplied: $0, bytesPerRow: 512 * 4) }
        }
        try store.finish()
        return store
    }

    private func movingDisc(frames: Int) throws -> FrameStore {
        try store(frames: frames) { frame, x, y in
            let dx = x - 150 - frame * 10, dy = y - 256
            return dx * dx + dy * dy < 10_000 ? (230, 60, 60, 255) : (0, 0, 0, 0)
        }
    }

    func testAnimatedStickerMeetsWhatsAppRules() throws {
        let result = try AnimatedWebP.encodeFitting(frames: movingDisc(frames: 12), frameDurationMS: 80)
        let info = try WebPInfo(data: result.data)
        try info.validateForWhatsApp()
        XCTAssertEqual(info.durationMS, 960)
        XCTAssertEqual(result.frameStep, 1)
        if let path = ProcessInfo.processInfo.environment["WEBP_OUT"] {
            try result.data.write(to: URL(fileURLWithPath: path))
        }
    }

    func testStillStickerIsRejected() throws {
        let frames = try store(frames: 5) { _, x, _ in x < 200 ? (255, 255, 255, 255) : (0, 0, 0, 0) }
        let data = try AnimatedWebP.encode(frames: frames, frameDurationMS: 100, quality: 50)
        XCTAssertThrowsError(try WebPInfo(data: data).validateForWhatsApp()) {
            XCTAssertEqual($0 as? WebPError, .notAnimated)
        }
    }

    func testHeavyContentIsReducedUntilItFits() throws {
        var random = SystemRandomNumberGenerator()
        let frames = try store(frames: 24) { _, x, y in
            guard (x / 4 + y / 4) % 2 == 0 else { return (90, 120, 90, 255) }
            let v = UInt8(truncatingIfNeeded: random.next())
            return (v, v / 2, 200, 255)
        }
        do {
            let result = try AnimatedWebP.encodeFitting(frames: frames, frameDurationMS: 50)
            XCTAssertLessThanOrEqual(result.data.count, WhatsAppLimits.maxAnimatedBytes)
            XCTAssertEqual(try WebPInfo(data: result.data).durationMS, 24 * 50)
            XCTAssertTrue(result.frameStep > 1 || result.quality < 80)
        } catch WebPError.tooLarge {
            XCTFail("Debió caber reduciendo calidad y fotogramas")
        }
    }

    func testImpossibleSizeFailsClearly() throws {
        let frames = try movingDisc(frames: 4)
        XCTAssertThrowsError(try AnimatedWebP.encodeFitting(frames: frames, frameDurationMS: 80, maxBytes: 100)) {
            guard case WebPError.tooLarge = $0 else { return XCTFail("\($0)") }
        }
    }

    func testGarbageIsInvalid() {
        XCTAssertThrowsError(try WebPInfo(data: Data([1, 2, 3])))
        XCTAssertThrowsError(try WebPInfo(data: Data()))
    }

    func testPayload() throws {
        let webp = try AnimatedWebP.encodeFitting(frames: movingDisc(frames: 4), frameDurationMS: 100).data
        let tray = Data([1, 2, 3])
        var pack = StickerPack(name: " Familia ", publisher: "Yo", stickers: [StickerItem(emojis: ["😀", "🎉", "❤️", "🔥"]), StickerItem()])
        XCTAssertThrowsError(try WhatsAppPayload.make(pack: pack, trayPNG: tray) { _ in webp }) {
            XCTAssertEqual($0 as? PackError, .wrongStickerCount(2))
        }

        pack.stickers.append(StickerItem())
        let data = try WhatsAppPayload.make(pack: pack, trayPNG: tray) { _ in webp }
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["name"] as? String, "Familia")
        XCTAssertEqual(json["animated_sticker_pack"] as? Bool, true)
        XCTAssertEqual(json["tray_image"] as? String, tray.base64EncodedString())
        let stickers = try XCTUnwrap(json["stickers"] as? [[String: Any]])
        XCTAssertEqual(stickers.count, 3)
        XCTAssertEqual((stickers[0]["emojis"] as? [String])?.count, 3)
        XCTAssertEqual(Data(base64Encoded: stickers[0]["image_data"] as? String ?? ""), webp)

        pack.name = "  "
        XCTAssertThrowsError(try WhatsAppPayload.make(pack: pack, trayPNG: tray) { _ in webp })
    }
}

final class LibraryTests: XCTestCase {
    func testSaveEditAndDelete() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = StickerLibrary(root: root)
        XCTAssertEqual(try library.loadPacks(), [])

        let original = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        try Data([9]).write(to: original)
        defer { try? FileManager.default.removeItem(at: original) }

        var document = StickerDocument(mediaKind: .video)
        document.texts = [TextLayer(text: "¡Hola! 😄")]
        document.strokes = [BrushStroke(mode: .erase, points: [.center], width: 0.1)]
        let id = UUID()
        try library.saveSticker(id, document: document, webp: Data([1]), thumbnail: Data([2]), source: original)
        XCTAssertEqual(try library.loadDocument(for: id), document)
        XCTAssertEqual(library.sourceURL(for: id)?.pathExtension, "mov")

        // Volver a guardar usando el original ya guardado no debe borrarlo.
        try library.saveSticker(id, document: document, webp: Data([3]), thumbnail: Data([2]), source: library.sourceURL(for: id))
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(library.sourceURL(for: id))), Data([9]))
        XCTAssertEqual(try Data(contentsOf: library.webpURL(for: id)), Data([3]))

        let pack = StickerPack(name: "A", publisher: "B", stickers: [StickerItem(id: id)])
        try library.savePacks([pack])
        XCTAssertEqual(try library.loadPacks(), [pack])

        try library.deleteFiles(for: id)
        XCTAssertNil(library.sourceURL(for: id))
        XCTAssertNoThrow(try library.deleteFiles(for: id))
    }
}
