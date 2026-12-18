// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PluginBookStatus",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14),
        .iOS(.v17),
        .visionOS(.v2),
    ],
    products: [
        .library(
            name: "PluginBookStatus",
            targets: ["PluginBookStatus"]
        )
    ],
    dependencies: [
        .package(name: "KitMagic", path: "../MagicKit"),
        .package(url: "https://github.com/lumi-softworks/LumiUI", from: "1.23.0"),
        .package(url: "https://github.com/lumi-softworks/LumiKernel.git", from: "1.1.3"),
        .package(path: "../ProviderPlugin"),
        .package(path: "../ProviderScene"),
        .package(path: "../ProviderPlayback"),
        .package(path: "../ProviderControlView"),
        .package(path: "../ProviderBook"),
        .package(url: "https://github.com/lumi-softworks/LumiProviders.git", from: "1.28.4"),
    ],
    targets: [
        .target(
            name: "PluginBookStatus",
            dependencies: [
                .product(name: "MagicKit", package: "KitMagic"),
                .product(name: "LumiUI", package: "LumiUI"),
                .product(name: "KernelCore", package: "LumiKernel"),
                .product(name: "ProviderPlugin", package: "ProviderPlugin"),
                .product(name: "ProviderScene", package: "ProviderScene"),
                .product(name: "ProviderPlayback", package: "ProviderPlayback"),
                .product(name: "ProviderControlView", package: "ProviderControlView"),
                .product(name: "ProviderBook", package: "ProviderBook"),
                .product(name: "ProviderDocsView", package: "LumiProviders"),
            ],
            path: ".",
            sources: ["Sources"],
            resources: [
                .process("Resources/Localizable.xcstrings")
            ]
        ),
        .testTarget(
            name: "BookStatusPluginTests",
            dependencies: [
                "PluginBookStatus",
                .product(name: "KernelCore", package: "LumiKernel"),
                .product(name: "ProviderPlugin", package: "ProviderPlugin"),
                .product(name: "ProviderScene", package: "ProviderScene"),
                .product(name: "ProviderPlayback", package: "ProviderPlayback"),
                .product(name: "ProviderControlView", package: "ProviderControlView"),
                .product(name: "ProviderBook", package: "ProviderBook"),
                .product(name: "ProviderDocsView", package: "LumiProviders"),
            ],
            path: "Tests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
