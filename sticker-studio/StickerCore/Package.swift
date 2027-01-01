// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "StickerCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "StickerCore", targets: ["StickerCore"])
    ],
    dependencies: [
        .package(url: "https://github.com/SDWebImage/libwebp-Xcode.git", exact: "1.5.0")
    ],
    targets: [
        .target(
            name: "StickerCore",
            dependencies: [.product(name: "libwebp", package: "libwebp-Xcode")]
        ),
        .testTarget(name: "StickerCoreTests", dependencies: ["StickerCore"])
    ]
)
