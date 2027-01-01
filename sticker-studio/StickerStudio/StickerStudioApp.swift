import SwiftUI

@main
struct StickerStudioApp: App {
    @State private var library = LibraryModel()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(library)
        }
    }
}
