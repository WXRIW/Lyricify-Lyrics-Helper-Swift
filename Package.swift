// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LyricifyLyricsHelper",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "LyricifyLyricsHelper", targets: ["LyricifyLyricsHelper"])],
    targets: [
        .target(name: "LyricifyLyricsHelper", linkerSettings: [.linkedLibrary("z")]),
        .testTarget(name: "LyricifyLyricsHelperTests", dependencies: ["LyricifyLyricsHelper"], resources: [.copy("Fixtures")])
    ]
)
