// swift-tools-version: 6.0
// Sans UIKit, testé par `swift test` sur le runner macOS.
// WireKit : Frame.swift, Channel.swift, Session.swift et leurs tests, copiés tels quels de fmctools/companion
// (ios/WireKit, commit 554e8e3, licence MIT : Sources/WireKit/LICENSE-companion).
// AskProto : le protocole « a1 » de l'appli montre Ask Claude, la mise en forme des textes, l'appel à Claude et sa
// mémoire (outil memory).
// Copies du projet (vérifiées par scripts/win/iphone-sync.ps1) : Tests/AskProtoTests/vectors.txt = proto/vectors.txt,
// Tests/AskProtoTests/pages.json = proto/pages.json, Tests/AskProtoTests/memory-cases.json = proto/memory-cases.json,
// Sources/AskProto/fold.txt = proto/fold.txt.
import PackageDescription

let package = Package(
    name: "AskKit",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "WireKit", targets: ["WireKit"]),
        .library(name: "AskProto", targets: ["AskProto"]),
    ],
    targets: [
        .target(name: "WireKit", exclude: ["LICENSE-companion"]),
        .target(name: "AskProto", dependencies: ["WireKit"], resources: [.copy("fold.txt")]),
        .testTarget(name: "WireKitTests", dependencies: ["WireKit"], resources: [.copy("vectors.json")]),
        .testTarget(name: "AskProtoTests", dependencies: ["AskProto", "WireKit"],
                    resources: [.copy("vectors.txt"), .copy("pages.json"), .copy("memory-cases.json"),
                                .copy("action-cases.json")]),
    ]
)
