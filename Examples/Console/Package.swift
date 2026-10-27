// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "HelperExample",
    platforms: [.macOS(.v13), .iOS(.v16)],
    dependencies: [.package(path: "../..")],
    targets: [.executableTarget(name: "HelperExample", dependencies: [
        .product(name: "LyricifyLyricsHelper", package: "Lyricify-Lyrics-Helper-Swift")
    ])]
)
