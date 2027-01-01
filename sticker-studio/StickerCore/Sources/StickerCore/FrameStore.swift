import Foundation

/// Fotogramas ya dibujados, en disco y no en memoria: 100 cuadros de 512×512
/// son 100 MB y hay que recorrerlos varias veces al buscar el tamaño ideal.
public final class FrameStore {
    public let width: Int
    public let height: Int
    public private(set) var count = 0

    private let url: URL
    private var writer: FileHandle?
    private var mapped: Data?
    private var frameBytes: Int { width * height * 4 }

    public init(width: Int, height: Int) throws {
        self.width = width
        self.height = height
        url = FileManager.default.temporaryDirectory.appendingPathComponent("frames-\(UUID().uuidString).rgba")
        try Data().write(to: url)
        writer = try FileHandle(forWritingTo: url)
    }

    deinit {
        try? writer?.close()
        try? FileManager.default.removeItem(at: url)
    }

    /// Agrega un fotograma RGBA con alfa premultiplicado (lo que produce Core Graphics).
    public func append(premultiplied pixels: UnsafeRawBufferPointer, bytesPerRow: Int) throws {
        guard let writer else { throw WebPError.encodingFailed("El almacén de fotogramas ya está cerrado.") }
        var frame = Data(count: frameBytes)
        frame.withUnsafeMutableBytes { raw in
            let dst = raw.bindMemory(to: UInt8.self)
            let src = pixels.bindMemory(to: UInt8.self)
            for y in 0..<height {
                var s = y * bytesPerRow
                var d = y * width * 4
                for _ in 0..<width {
                    let alpha = UInt32(src[s + 3])
                    if alpha == 255 {
                        dst[d] = src[s]; dst[d + 1] = src[s + 1]; dst[d + 2] = src[s + 2]; dst[d + 3] = 255
                    } else if alpha > 0 {
                        for c in 0..<3 {
                            dst[d + c] = UInt8(min(255, (UInt32(src[s + c]) * 255 + alpha / 2) / alpha))
                        }
                        dst[d + 3] = UInt8(alpha)
                    }
                    s += 4
                    d += 4
                }
            }
        }
        try writer.write(contentsOf: frame)
        count += 1
    }

    /// Cierra la escritura y deja los fotogramas listos para leer.
    public func finish() throws {
        try writer?.close()
        writer = nil
        mapped = try Data(contentsOf: url, options: .alwaysMapped)
    }

    func withFrame<T>(_ index: Int, _ body: (UnsafePointer<UInt8>) throws -> T) throws -> T {
        guard let mapped, index < count else { throw WebPError.encodingFailed("Fotograma \(index) no disponible.") }
        return try mapped.withUnsafeBytes { raw in
            try body(raw.bindMemory(to: UInt8.self).baseAddress! + index * frameBytes)
        }
    }
}
