// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MenuOCR",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "MenuOCRLib", targets: ["MenuOCRLib"]),
        .executable(name: "MenuOCR", targets: ["MenuOCR"]),
    ],
    targets: [
        .target(
            name: "MenuOCRLib",
            path: "Sources/MenuOCRLib",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Vision"),
                .linkedFramework("PDFKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("CryptoKit"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .executableTarget(
            name: "MenuOCR",
            dependencies: ["MenuOCRLib"],
            path: "Sources/MenuOCR"
        ),
        .testTarget(
            name: "MenuOCRLibTests",
            dependencies: ["MenuOCRLib"],
            path: "Tests/MenuOCRLibTests"
        ),
    ],
    swiftLanguageVersions: [.v5]
)
