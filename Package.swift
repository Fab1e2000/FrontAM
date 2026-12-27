// swift-tools-version: 6.2
import Foundation
import PackageDescription

let packageBase = URL(filePath: Context.packageDirectory, directoryHint: .isDirectory).resolvingSymlinksInPath()
let lnPopupControllerTargetPrefix = "Vendor/LNPopupController/LNPopupController/"
let lnPopupControllerPrivateStart = URL(
    filePath: "\(lnPopupControllerTargetPrefix)LNPopupController/Private",
    relativeTo: packageBase
)

func lnPopupControllerRelativePath(_ url: URL) -> String {
    var path = url.resolvingSymlinksInPath().path
    path.replace(packageBase.path, with: "")
    path = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    return String(path.dropFirst(lnPopupControllerTargetPrefix.count))
}

var lnPopupControllerCSettings: [PackageDescription.CSetting] = [
    .headerSearchPath(lnPopupControllerRelativePath(lnPopupControllerPrivateStart)),
]
if let enumerator = FileManager.default.enumerator(
    at: lnPopupControllerPrivateStart,
    includingPropertiesForKeys: [.isDirectoryKey],
    options: [.skipsHiddenFiles, .skipsPackageDescendants]
) {
    for case let fileURL as URL in enumerator {
        if (try? fileURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            lnPopupControllerCSettings.append(.headerSearchPath(lnPopupControllerRelativePath(fileURL)))
        }
    }
}

let package = Package(
    name: "FrontAM",
    defaultLocalization: "zh-Hans",
    platforms: [.iOS("27.0")],
    products: [
        .library(name: "FrontAMCore", targets: ["FrontAMCore"]),
        .library(name: "FrontAMPlayer", targets: ["FrontAMPlayer"]),
        .library(name: "FrontAMPopup", targets: ["FrontAMPopup"]),
        .library(name: "FrontAMNavigation", targets: ["FrontAMNavigation"]),
        .library(name: "FrontAMPages", targets: ["FrontAMPages"]),
        .library(name: "FrontAM", targets: ["FrontAM"]),
    ],
    dependencies: [
        .package(url: "https://github.com/LeoNatan/LNSwiftUIUtils.git", from: "1.1.5"),
        .package(url: "https://github.com/LeoNatan/LNSystemMarqueeLabel", from: "0.1.2"),
        .package(url: "https://github.com/kmgcc/melismakit.git", from: "1.2.0"),
    ],
    targets: [
        .target(
            name: "LNPopupController-ObjC",
            dependencies: [
                .product(name: "LNSystemMarqueeLabel", package: "LNSystemMarqueeLabel"),
            ],
            path: "Vendor/LNPopupController/LNPopupController",
            exclude: ["Info.plist", "LNPopupController/Private/Swift"],
            publicHeadersPath: "include",
            cSettings: lnPopupControllerCSettings
        ),
        .target(
            name: "LNPopupController-SwiftPrivate",
            dependencies: ["LNPopupController-ObjC"],
            path: "Vendor/LNPopupController/LNPopupController/LNPopupController/Private/Swift",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "LNPopupController",
            dependencies: ["LNPopupController-ObjC"],
            path: "Vendor/LNPopupController/LNPopupController+Swift",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "LNPopupUI",
            dependencies: [
                .product(name: "LNSwiftUIUtils", package: "LNSwiftUIUtils"),
                "LNPopupController",
                "LNPopupController-ObjC",
                "LNPopupController-SwiftPrivate",
            ],
            path: "Vendor/LNPopupUI/Sources/LNPopupUI",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(name: "FrontAMCore", resources: [.process("Resources")]),
        .target(
            name: "FrontAMPlayer",
            dependencies: [
                "FrontAMCore",
                .product(name: "MelismaControls", package: "melismakit"),
            ],
            resources: [.process("Resources")]
        ),
        .target(
            name: "FrontAMPopup",
            dependencies: [
                "FrontAMCore",
                "FrontAMPlayer",
                "LNPopupUI",
                .product(name: "MelismaControls", package: "melismakit"),
            ],
            resources: [.process("Resources")]
        ),
        .target(name: "FrontAMNavigation", dependencies: ["FrontAMCore"], resources: [.process("Resources")]),
        .target(name: "FrontAMPages", dependencies: ["FrontAMCore", "FrontAMNavigation"], resources: [.process("Resources")]),
        .target(name: "FrontAM", dependencies: ["FrontAMCore", "FrontAMPlayer", "FrontAMPopup", "FrontAMNavigation", "FrontAMPages"]),
        .testTarget(name: "FrontAMCoreTests", dependencies: ["FrontAMCore"]),
        .testTarget(name: "FrontAMNavigationTests", dependencies: ["FrontAMNavigation"]),
        .testTarget(name: "FrontAMPagesTests", dependencies: ["FrontAMPages"]),
        .testTarget(name: "FrontAMPlayerTests", dependencies: ["FrontAMPlayer"]),
        .testTarget(name: "FrontAMPopupTests", dependencies: ["FrontAMPopup", "LNPopupController"]),
    ],
    swiftLanguageModes: [.v6],
    cxxLanguageStandard: .gnucxx20
)
