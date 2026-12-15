// swift-tools-version: 6.2
import PackageDescription

// PostiesKit is everything Posties does apart from its windows: the
// notes mirror over Jinx (PostiesKit) and a command-line tool for
// driving it without the app (posties).
let package = Package(
  name: "PostiesKit",
  platforms: [
    .macOS("27.0"),
  ],
  products: [
    .library(name: "PostiesKit", targets: ["PostiesKit"]),
    .executable(name: "posties", targets: ["PostiesCLI"]),
  ],
  dependencies: [
    .package(path: "../../jinx"),
  ],
  targets: [
    .target(
      name: "PostiesKit",
      dependencies: [
        .product(name: "Jinx", package: "jinx"),
        .product(name: "JinxJSON", package: "jinx"),
        .product(name: "JinxPatch", package: "jinx"),
        .product(name: "JinxStore", package: "jinx"),
        .product(name: "JinxWire", package: "jinx"),
      ]
    ),
    .executableTarget(
      name: "PostiesCLI",
      dependencies: ["PostiesKit"]
    ),
    .testTarget(
      name: "PostiesKitTests",
      dependencies: [
        "PostiesKit",
        .product(name: "JinxJSON", package: "jinx"),
        .product(name: "JinxWire", package: "jinx"),
      ]
    ),
  ]
)
