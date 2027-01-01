import UIKit

struct StickerFont: Identifiable {
    let id: String
    let name: String
    private let make: (CGFloat) -> UIFont?

    func uiFont(size: CGFloat) -> UIFont {
        make(size) ?? .systemFont(ofSize: size, weight: .heavy)
    }

    static func named(_ id: String) -> StickerFont {
        all.first { $0.id == id } ?? all[0]
    }

    static let all: [StickerFont] = [
        StickerFont(id: "rounded", name: "Redonda") { size in
            let base = UIFont.systemFont(ofSize: size, weight: .black)
            return base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) }
        },
        installed("Futura-CondensedExtraBold", "Meme"),
        installed("AvenirNext-Heavy", "Moderna"),
        installed("MarkerFelt-Wide", "Marcador"),
        installed("ChalkboardSE-Bold", "Cómic"),
        installed("Noteworthy-Bold", "Nota"),
        installed("SnellRoundhand-Black", "Caligrafía"),
        installed("AmericanTypewriter-Bold", "Máquina"),
        installed("Copperplate-Bold", "Clásica"),
        installed("Menlo-Bold", "Código"),
    ]

    private static func installed(_ id: String, _ name: String) -> StickerFont {
        StickerFont(id: id, name: name) { UIFont(name: id, size: $0) }
    }
}
