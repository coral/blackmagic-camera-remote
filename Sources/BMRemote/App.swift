import AppKit
import CameraCore
import Observation
import SwiftUI

/// Starts without a SwiftUI `App`, which needs a scene. An empty `Settings` scene
/// can open as a blank window.
@main
enum BMRemote {
  @MainActor static func main() {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.mainMenu = mainMenu()
    withExtendedLifetime(delegate) { app.run() }
  }

  /// Never visible, but its shortcuts work in the panel's text fields.
  @MainActor private static func mainMenu() -> NSMenu {
    let edit = NSMenu(title: "Edit")
    edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
    edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
    edit.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
    edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
    edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
    let app = NSMenu()
    app.addItem(
      withTitle: "Quit BM Remote", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    let menu = NSMenu()
    for submenu in [app, edit] {
      menu.addItem(withTitle: submenu.title, action: nil, keyEquivalent: "").submenu = submenu
    }
    return menu
  }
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
  private(set) var modal = false
  /// Setup should start with naming a new scene.
  var store = false

  /// Shows an alert or file panel while keeping the remote open.
  func present<Result>(_ dialog: () -> Result) -> Result {
    modal = true
    defer { modal = false }
    return dialog()
  }
}

final class RemotePanel: NSPanel {
  /// The transfer bar adds a row at the top.
  static func size(withTransfers: Bool) -> CGSize {
    CGSize(width: 360, height: withTransfers ? 670 : 640)
  }

  override var canBecomeKey: Bool { true }

  convenience init() {
    self.init(
      contentRect: CGRect(origin: .zero, size: Self.size(withTransfers: false)),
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
  let watcher = ClipWatcher()
  let ui = Presentation()
  let panel = RemotePanel()
  private lazy var item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.accessory)
    panel.delegate = self
    panel.contentView = NSHostingView(rootView: Console(camera: camera, watcher: watcher, ui: ui))
    item.button?.target = self
    item.button?.action = #selector(statusClick(_:))
    item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    camera.start()
    watcher.start(camera)
    follow({ self.watcher.enabled }, apply: resizePanel)
    follow({ self.camera.connected && self.camera.recording == true }, apply: updateIcon)
    #if DEBUG
      inspectIfRequested()
    #endif
  }

  /// Applies an observable value now, and again whenever it changes.
  private func follow<Value: Equatable & Sendable>(
    _ value: @escaping @MainActor () -> Value, last: Value? = nil,
    apply: @escaping @MainActor (Value) -> Void
  ) {
    let current = value()
    withObservationTracking {
      _ = value()
    } onChange: {
      Task { @MainActor in self.follow(value, last: current, apply: apply) }
    }
    if current != last { apply(current) }
  }

  /// Keeps the top edge in place, unless the panel would leave the screen.
  private func resizePanel(withTransfers: Bool) {
    var frame = panel.frame
    let height = RemotePanel.size(withTransfers: withTransfers).height
    frame.origin.y = frame.maxY - height
    frame.size.height = height
    if let screen = panel.screen { frame.origin.y = max(screen.visibleFrame.minY, frame.origin.y) }
    panel.setFrame(frame, display: true)
  }

  private func updateIcon(recording: Bool) {
    item.button?.image = NSImage(
      systemSymbolName: recording ? "record.circle.fill" : "video.fill",
      accessibilityDescription: recording ? "Recording" : "BM Remote")
    item.button?.contentTintColor = recording ? .systemRed : nil
    item.button?.toolTip = recording ? "BM Remote · Recording" : "BM Remote"
  }

  @objc private func statusClick(_ sender: NSStatusBarButton) {
    guard let event = NSApp.currentEvent,
      event.type == .rightMouseUp || event.modifierFlags.contains(.control)
    else {
      toggle()
      return
    }

    // Pop up a transient menu so left clicks still go straight to the panel.
    let menu = NSMenu()
    menu.addItem(
      withTitle: panel.isVisible ? "Hide Panel" : "Show Panel",
      action: #selector(toggle), keyEquivalent: ""
    ).target = self
    menu.addItem(.separator())
    menu.addItem(
      withTitle: "Quit BM Remote", action: #selector(NSApplication.terminate), keyEquivalent: "q"
    ).target = NSApp
    ui.present {
      _ = menu.popUp(
        positioning: nil, at: NSPoint(x: 0, y: sender.isFlipped ? sender.bounds.maxY : 0),
        in: sender)
    }
  }

  @objc private func toggle() {
    if panel.isVisible {
      panel.orderOut(nil)
      return
    }
    guard let window = item.button?.window, let screen = window.screen else { return }
    let visible = screen.visibleFrame
    if !ui.pinned || panel.frame.intersection(visible).height < 200 {
      let width = panel.frame.width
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
