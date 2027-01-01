import ImageIO
import SwiftUI

/// Reproduce un WebP animado del disco.
struct AnimatedWebPView: UIViewRepresentable {
    let url: URL
    let revision: Int

    final class Player {
        private var generation = 0
        private var current: (URL, Int)?

        func play(_ url: URL, revision: Int, in view: UIImageView) {
            if let current, current == (url, revision) { return }
            current = (url, revision)
            generation += 1
            let mine = generation
            CGAnimateImageAtURLWithBlock(url as CFURL, nil) { [weak self, weak view] _, image, stop in
                guard let self, let view, self.generation == mine else {
                    stop.pointee = true
                    return
                }
                view.image = UIImage(cgImage: image)
            }
        }

        func stop() { generation += 1 }
    }

    func makeCoordinator() -> Player { Player() }

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        context.coordinator.play(url, revision: revision, in: view)
    }

    static func dismantleUIView(_ view: UIImageView, coordinator: Player) {
        coordinator.stop()
    }
}
