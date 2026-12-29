// swift-tools-version: 6.0
import PackageDescription

// A portable test target for the same source and test files the iOS scheme uses.
// Pagefin.xcodeproj owns the app, platform processing, extensions and UI tests.
let package = Package(
    name: "PagefinCoreChecks",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "Pagefin", path: "Pagefin/Core"),
        .testTarget(
            name: "PagefinTests", dependencies: ["Pagefin"], path: "PagefinTests",
            exclude: [
                "AutomationTests.swift", "BuildNineTests.swift", "CameraTests.swift", "FeatureTests.swift",
                "Build12ModeTests.swift", "Build12OCRTests.swift", "HybridCaptureTests.swift",
                "PaletteTests.swift", "ProcessingTests.swift", "EditorLifetimeTests.swift", "PrivateProfileTests.swift",
                "PreviewTests.swift", "ScanReaderTests.swift", "Replay",
            ],
            sources: ["PagefinTests.swift", "TextRecoveryTests.swift", "RedactionTests.swift"]),
    ])
