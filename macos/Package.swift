// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Nocturne",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(name: "Nocturne", targets: ["Nocturne"]),
    ],
    targets: [
        .target(
            name: "NocturneCore",
            path: "Sources/NocturneCore"
        ),
        .target(
            name: "NocturneDSP",
            path: "Sources/NocturneDSP",
            publicHeadersPath: "include",
            cxxSettings: [
                .headerSearchPath("."),
            ]
        ),
        .target(
            name: "NocturneUI",
            dependencies: [
                "NocturneCore",
                "NocturneDSP",
            ],
            path: "Sources/NocturneUI",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Combine"),
            ]
        ),
        .executableTarget(
            name: "Nocturne",
            dependencies: [
                "NocturneCore",
                "NocturneUI",
            ],
            path: "Sources/Nocturne"
        ),
        .executableTarget(
            name: "NocturneChecks",
            dependencies: [
                "NocturneCore",
                "NocturneDSP",
            ],
            path: "Tests/NocturneChecks"
        ),
        .executableTarget(
            name: "NocturneSnapshots",
            dependencies: [
                "NocturneCore",
                "NocturneUI",
            ],
            path: "Tests/NocturneSnapshots"
        ),
    ],
    swiftLanguageModes: [.v5],
    cxxLanguageStandard: .cxx17
)
