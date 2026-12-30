#if DEBUG
  import AppKit

  extension AppDelegate {
    /// `BMRemote --inspect [folder]` prints what the camera reports, saves an
    /// image of each page, and quits. Add `-cameraAddress host` to choose a camera.
    func inspectIfRequested() {
      let arguments = CommandLine.arguments
      guard let flag = arguments.firstIndex(of: "--inspect") else { return }
      let folder =
        arguments.dropFirst(flag + 1).first.flatMap { $0.hasPrefix("-") ? nil : $0 } ?? "/tmp"
      Task {
        try? await Task.sleep(for: .seconds(5))
        print("Connected:", camera.connected, camera.data.keys.sorted(), camera.error ?? "")
        panel.center()
        panel.orderFront(nil)
        for page in Page.allCases {
          ui.page = page
          try? await Task.sleep(for: .milliseconds(350))
          save(to: URL(fileURLWithPath: folder).appending(path: "BMRemote-\(page.rawValue).png"))
        }
        NSApp.terminate(nil)
      }
    }

    private func save(to url: URL) {
      guard let view = panel.contentView,
        let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)
      else { return }
      view.cacheDisplay(in: view.bounds, to: image)
      try? image.representation(using: .png, properties: [:])?.write(to: url)
    }
  }
#endif
