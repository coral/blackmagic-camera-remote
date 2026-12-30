import AppKit
import CameraCore
import Observation
import SwiftUI

@main
struct BMRemote: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
  var body: some Scene { Settings { EmptyView() } }
}

enum Page: String, CaseIterable {
  case camera = "CAMERA"
  case color = "COLOR"
  case audio = "AUDIO"
  case format = "FORMAT"
  case setup = "SETUP"
}

@MainActor @Observable
final class Presentation {
  var page = Page.camera
  var visible = false
  /// Stays open and in place when another window becomes active.
  var pinned = false
  /// An alert or file panel is open, so losing focus shouldn't hide the remote.
  var modal = false
  /// Setup should start with naming a new scene.
  var store = false
}

final class RemotePanel: NSPanel {
  static let size = CGSize(width: 360, height: 640)
  override var canBecomeKey: Bool { true }

  convenience init() {
    self.init(
      contentRect: CGRect(origin: .zero, size: Self.size),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    hidesOnDeactivate = false
    level = .floating
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    isMovableByWindowBackground = true
  }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  let camera = Camera()
  let ui = Presentation()
  let panel = RemotePanel()
  private lazy var item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  private var iconShowsRecording: Bool?

  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.accessory)
    panel.delegate = self
    panel.contentView = NSHostingView(rootView: Console(camera: camera, ui: ui))
    item.button?.target = self
    item.button?.action = #selector(toggle)
    camera.start()
    updateIcon()
    #if DEBUG
      inspectIfRequested()
    #endif
  }

  private func updateIcon() {
    let recording = withObservationTracking {
      camera.connected && camera.recording == true
    } onChange: { [weak self] in
      Task { @MainActor in self?.updateIcon() }
    }
    guard recording != iconShowsRecording else { return }
    iconShowsRecording = recording
    item.button?.image = NSImage(
      systemSymbolName: recording ? "record.circle.fill" : "video.fill",
      accessibilityDescription: recording ? "Recording" : "BM Remote")
    item.button?.contentTintColor = recording ? .systemRed : nil
  }

  @objc private func toggle() {
    if panel.isVisible {
      panel.orderOut(nil)
      return
    }
    guard let window = item.button?.window, let screen = window.screen else { return }
    let visible = screen.visibleFrame
    if !ui.pinned || panel.frame.intersection(visible).height < 200 {
      let width = RemotePanel.size.width
      let x = max(visible.minX, min(window.frame.midX - width / 2, visible.maxX - width))
      panel.setFrameTopLeftPoint(CGPoint(x: x, y: visible.maxY - 4))
    }
    panel.makeKeyAndOrderFront(nil)
  }

  func windowDidChangeOcclusionState(_ notification: Notification) {
    ui.visible = panel.occlusionState.contains(.visible)
  }

  func windowDidResignKey(_ notification: Notification) {
    Task { @MainActor in
      let hasChild = panel.attachedSheet != nil || panel.childWindows?.isEmpty == false
      if !ui.pinned && !ui.modal && !panel.isKeyWindow && !hasChild { panel.orderOut(nil) }
    }
  }
}
