// swift-tools-version:5.3
import PackageDescription

// MapLibre Native iOS 7.0.0 + maplibre/maplibre-native#5192 and this fork's #1 and #2, built from 5b15b9b.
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
            url: "https://github.com/RentLog/maplibre-native/releases/download/ios-v7.0.0-rentlog.2/MapLibre.dynamic.xcframework.zip",
            checksum: "bb1130390864f3178112c63ff0c33e837fc2a7984a9c4515277c3b8533458153")
    ]
)
