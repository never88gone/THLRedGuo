// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "THLRedLookFramework",
    platforms: [
        .tvOS(.v17)
    ],
    products: [
        .library(
            name: "THLRedLookFramework",
            targets: ["THLRedLookFramework"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/onevcat/Kingfisher.git", from: "8.0.0"),
        .package(url: "https://github.com/Alamofire/Alamofire.git", from: "5.10.0"),
        .package(url: "https://github.com/siteline/swiftui-introspect.git", from: "26.0.0"),
        .package(url: "https://github.com/never88gone/THLTVTopShelf.git", from: "2.2.0")
    ],
    targets: [
        .target(
            name: "THLRedLookFramework",
            dependencies: [
                .product(name: "Kingfisher", package: "Kingfisher"),
                .product(name: "Alamofire", package: "Alamofire"),
                .product(name: "SwiftUIIntrospect", package: "swiftui-introspect"),
                .product(name: "THLTVTopShelf", package: "THLTVTopShelf")
            ],
            path: "tvos/THLRedLookFramework",
            sources: ["Sources/THLRedLookFramework"],
            resources: [
                .process("Resources")
            ]
        )
    ]
)
