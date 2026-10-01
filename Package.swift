// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LetsHearIt",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "LetsHearIt", targets: ["LetsHearIt"])
    ],
    targets: [
        .executableTarget(
            name: "LetsHearIt",
            path: "Sources/LetsHearIt",
            linkerSettings: [.linkedFramework("SwiftUI"), .linkedFramework("PDFKit"), .linkedFramework("AVFoundation"), .linkedFramework("CoreAudio")]
        )
    ]
)
