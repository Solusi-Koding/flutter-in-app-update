// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "in_app_update_all",
    platforms: [
        .iOS("13.0")
    ],
    products: [
        .library(name: "in-app-update-all", targets: ["in_app_update_all"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "in_app_update_all",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ],
            resources: [
                .process("PrivacyInfo.xcprivacy")
            ]
        )
    ]
)
