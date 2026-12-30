// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "BMRemote", platforms: [.macOS(.v14)],
  targets: [
    .target(name: "CameraCore"),
    .target(name: "PanelKit"),
    .executableTarget(name: "BMRemote", dependencies: ["CameraCore", "PanelKit"]),
    .testTarget(name: "CameraCoreTests", dependencies: ["CameraCore"]),
    .testTarget(name: "BMRemoteTests", dependencies: ["BMRemote"]),
  ])
