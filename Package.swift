// swift-tools-version:5.3
import PackageDescription

// MapLibre Native iOS 7.0.0 + maplibre/maplibre-native#5192, built from this fork's `rentlog` branch.
let package = Package(
    name: "MapLibre Native",
    products: [
        .library(
            name: "MapLibre",
            targets: ["MapLibre"])
    ],
    dependencies: [
    ],
    targets: [
        .binaryTarget(
            name: "MapLibre",
            url: "https://github.com/RentLog/maplibre-native/releases/download/ios-v7.0.0-rentlog.1/MapLibre.dynamic.xcframework.zip",
            checksum: "64357bb8c75a5ab90eec4f6f1f0a54155da7f5552c9585cc06853d9498745369")
    ]
)
