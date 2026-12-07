// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "PluginAudioCopy",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14),
        .iOS(.v17),
        .visionOS(.v2),
    ],
    products: [
        .library(
            name: "PluginAudioCopy",
            targets: ["PluginAudioCopy"]
        ),
    ],
    dependencies: [
        .package(name: "KitMagic", path: "../MagicKit"),
        .package(url: "https://github.com/lumi-softworks/LumiUI", from: "1.23.0"),
        .package(url: "https://github.com/lumi-softworks/LumiKernel.git", from: "1.1.3"),
        .package(path: "../KitAppEvents"),
        .package(path: "../KitAudioRepositoryImport"),
        .package(path: "../ProviderPlugin"),
        .package(path: "../ProviderAudioLibrary"),
        .package(path: "../ProviderStoreKit"),
        .package(path: "../ProviderStorage"),
        .package(url: "https://github.com/lumi-softworks/LumiProviders.git", from: "1.28.4"),
    ],
    targets: [
        .target(
            name: "PluginAudioCopy",
            dependencies: [
                .product(name: "MagicKit", package: "KitMagic"),
                .product(name: "LumiUI", package: "LumiUI"),
                .product(name: "KernelCore", package: "LumiKernel"),
                .product(name: "ProviderPlugin", package: "ProviderPlugin"),
                .product(name: "KitAppEvents", package: "KitAppEvents"),
                .product(name: "KitAudioRepositoryImport", package: "KitAudioRepositoryImport"),
                .product(name: "ProviderDocsView", package: "LumiProviders"),
                .product(name: "ProviderAudioLibrary", package: "ProviderAudioLibrary"),
                .product(name: "ProviderStoreKit", package: "ProviderStoreKit"),
                .product(name: "CisumProviderStorage", package: "ProviderStorage"),
                .product(name: "ProviderStore", package: "LumiProviders"),
                .product(name: "ProviderToast", package: "LumiProviders"),
            ],
            path: ".",
            sources: ["Sources"],
            resources: [
                .process("Resources/Localizable.xcstrings"),
            ]
        ),
        .testTarget(
            name: "AudioCopyPluginTests",
            dependencies: [
                "PluginAudioCopy",
                .product(name: "ProviderAudioLibrary", package: "ProviderAudioLibrary"),
                .product(name: "KitAudioRepositoryImport", package: "KitAudioRepositoryImport"),
            ],
            path: "Tests"
        ),
    ]
)
