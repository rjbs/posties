// swift-tools-version: 6.2
import PackageDescription

// PostiesKit is everything Posties does apart from its windows: the
// notes mirror over Jinx and the local sticky state (PostiesKit), the
// SwiftUI scenes and views (PostiesUI), and a command-line tool for
// driving the mirror without the app (posties).  The app itself is little
// more than an entry point.
let package = Package(
  name: "PostiesKit",
  platforms: [
    .macOS("27.0"),
  ],
  products: [
    .library(name: "PostiesKit", targets: ["PostiesKit"]),
    .library(name: "PostiesUI", targets: ["PostiesUI"]),
    .executable(name: "posties", targets: ["PostiesCLI"]),
  ],
  dependencies: [
    .package(path: "../../jinx"),
    .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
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
        .product(name: "GRDB", package: "GRDB.swift"),
      ]
    ),
    .target(
      name: "PostiesUI",
      dependencies: ["PostiesKit"]
    ),
    .executableTarget(
      name: "PostiesCLI",
      dependencies: ["PostiesKit"]
    ),
    .testTarget(
      name: "PostiesUITests",
      dependencies: ["PostiesUI", "PostiesKit"]
    ),
    .testTarget(
      name: "PostiesKitTests",
      dependencies: [
        "PostiesKit",
        .product(name: "JinxJSON", package: "jinx"),
        .product(name: "JinxStore", package: "jinx"),
        .product(name: "GRDB", package: "GRDB.swift"),
        .product(name: "JinxWire", package: "jinx"),
      ]
    ),
  ]
)
