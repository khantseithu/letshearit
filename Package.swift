// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LetsHearIt",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "LetsHearIt", targets: ["LetsHearIt"])
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.0")
    ],
    targets: [
        .executableTarget(
            name: "LetsHearIt",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/LetsHearIt",
            linkerSettings: [.linkedFramework("SwiftUI"), .linkedFramework("PDFKit"), .linkedFramework("AVFoundation"), .linkedFramework("CoreAudio"), .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        )
    ]
)
