import AppKit
import CameraCore
import Observation
import PanelKit
import SwiftUI

@main
struct BMRemote: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
  var body: some Scene { Settings { EmptyView() } }
}

final class RemotePanel: NSPanel {
  override var canBecomeKey: Bool { true }
}

@MainActor @Observable
final class Presentation {
  var pinned = false
  var modal = false
  var store = false
  var page = Page.camera
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  let camera = Camera()
  let ui = Presentation()
  let panel = RemotePanel(
    contentRect: .init(x: 0, y: 0, width: 360, height: 640),
    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  lazy var item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.accessory)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.hidesOnDeactivate = false
    panel.level = .floating
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.isMovableByWindowBackground = true
    panel.delegate = self
    panel.contentView = NSHostingView(rootView: Console(camera: camera, ui: ui))
    item.button?.target = self
    item.button?.action = #selector(toggle)
    camera.start()
    updateIcon()
    #if DEBUG
      if CommandLine.arguments.contains("--inspect") {
        Task {
          try? await Task.sleep(for: .seconds(5))
          print("Connected:", camera.connected, camera.data.keys.sorted(), camera.error ?? "")
          panel.center()
          panel.orderFront(nil)
          for page in Page.allCases {
            ui.page = page
            try? await Task.sleep(for: .milliseconds(350))
            guard let view = panel.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
            else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
              try? png.write(to: URL(fileURLWithPath: "/tmp/BMRemote-\(page.rawValue).png"))
            }
          }
          NSApp.terminate(nil)
        }
      }
    #endif
  }
  func updateIcon() {
    withObservationTracking {
      let recording = camera.connected && camera.recording == true
      item.button?.image = NSImage(
        systemSymbolName: recording ? "record.circle.fill" : "video.fill",
        accessibilityDescription: recording ? "Recording" : "BM Remote")
      item.button?.contentTintColor = recording ? .systemRed : nil
    } onChange: { [weak self] in
      Task { @MainActor in self?.updateIcon() }
    }
  }
  @objc func toggle() {
    if panel.isVisible {
      panel.orderOut(nil)
      return
    }
    guard let window = item.button?.window, let screen = window.screen else { return }
    let visible = screen.visibleFrame
    if !ui.pinned || panel.frame.intersection(visible).height < 200 {
      panel.setFrameTopLeftPoint(
        .init(
          x: max(visible.minX, min(window.frame.midX - 180, visible.maxX - 360)),
          y: visible.maxY - 4))
    }
    panel.makeKeyAndOrderFront(nil)
  }
  func windowDidResignKey(_ notification: Notification) {
    Task { @MainActor in
      if !ui.pinned && !ui.modal && !panel.isKeyWindow && panel.attachedSheet == nil
        && panel.childWindows?.isEmpty != false
      {
        panel.orderOut(nil)
      }
    }
  }
}

enum Page: String, CaseIterable {
  case camera = "CAMERA"
  case color = "COLOR"
  case audio = "AUDIO"
  case format = "FORMAT"
  case setup = "SETUP"
}

typealias JSON = [String: Any]
extension Camera {
  func obj(_ path: String) -> JSON { data[path] as? JSON ?? [:] }
  var recording: Bool? { obj("/transports/0/record")["recording"] as? Bool }
  var presets: [String] { obj("/presets")["presets"] as? [String] ?? [] }
  var active: String? { obj("/presets/active")["preset"] as? String }
  var channels: Int { obj("/audio/channels")["channels"] as? Int ?? 0 }
}
extension String {
  var scene: String { hasSuffix(".cset") ? String(dropLast(5)) : self }
}

struct Rule: View {
  var body: some View {
    VStack(spacing: 0) {
      Color.black.opacity(0.8).frame(height: 1)
      Color.white.opacity(0.13).frame(height: 1)
    }
  }
}

struct Console: View {
  let camera: Camera
  @Bindable var ui: Presentation
  var pages: [Page] {
    Page.allCases.filter {
      switch $0 {
      case .format: camera.formatSelection != nil
      case .audio: camera.channels > 0
      case .color: camera.data.keys.contains { $0.hasPrefix("/colorCorrection/") }
      default: true
      }
    }
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        Circle().fill(camera.connected ? Color.green : .orange).frame(width: 7, height: 7)
          .shadow(color: camera.connected ? .green : .orange, radius: 3)
        Text(
          (camera.obj("/system/product")["deviceName"] as? String ?? camera.address).uppercased()
        )
        .tracking(1).lineLimit(1)
        Spacer()
        Button {
          ui.pinned.toggle()
        } label: {
          Image(systemName: ui.pinned ? "pin.fill" : "pin").foregroundStyle(
            ui.pinned ? Color.orange : .white
          ).frame(width: 26, height: 22)
        }.buttonStyle(.plain).help("Pin")
      }.frame(width: 328, height: 24)
      Rule()
      Group {
        if ui.page == .setup {
          SetupPage(camera: camera, ui: ui)
        } else if !camera.connected {
          VStack(spacing: 16) {
            Text("OFFLINE").foregroundStyle(.secondary)
            Key(title: "RECONNECT", width: 98) { camera.connect(camera.address) }
          }
        } else {
          switch ui.page {
          case .camera: Dashboard(camera: camera, ui: ui)
          case .color: ColorPage(camera: camera)
          case .audio: AudioPage(camera: camera, ui: ui)
          case .format:
            if let active = camera.formatSelection {
              FormatPage(camera: camera, active: active).id(active)
            }
          case .setup: EmptyView()
          }
        }
      }.frame(width: 336, height: 494)
        .overlay(alignment: .bottom) {
          if let message = camera.error {
            Button {
              camera.error = nil
            } label: {
              HStack {
                Text(message).lineLimit(3)
                Spacer()
                Image(systemName: "xmark")
              }
              .padding(8).background(.black, in: RoundedRectangle(cornerRadius: 5)).foregroundStyle(
                .orange)
            }.buttonStyle(.plain)
          }
        }
      Rule()
      HStack(spacing: 14) {
        Timecode(camera: camera)
        Spacer(minLength: 0)
        if let rec = camera.recording {
          Button {
            camera.record(!rec)
          } label: {
            HStack(spacing: 5) {
              Image(systemName: rec ? "stop.fill" : "circle.fill").foregroundStyle(
                rec ? Color.white : .red)
              Text(rec ? "STOP" : "REC")
            }.frame(width: 69, height: 40)
          }.buttonStyle(KeyStyle(lit: rec, color: .red)).disabled(
            !camera.connected || camera.recordingPending || camera.formatPending)
        }
      }.frame(width: 328, height: 62)
      Rule()
      HStack(spacing: 7) {
        ForEach(pages, id: \.self) { p in
          Button {
            ui.page = p
          } label: {
            Text(p.rawValue).frame(maxWidth: .infinity, minHeight: 29)
          }.buttonStyle(KeyStyle(lit: ui.page == p))
        }
      }.frame(width: 332, height: 40)
    }
    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
    .frame(width: 360, height: 640)
    .background(
      LinearGradient(
        colors: [Color(white: 0.24), Color(white: 0.155), Color(white: 0.12)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
    )
    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.16)))
    .clipShape(RoundedRectangle(cornerRadius: 12))
    .environment(\.colorScheme, .dark)
    .onChange(of: pages) { _, new in if !new.contains(ui.page) { ui.page = .camera } }
  }
}

struct Timecode: View {
  let camera: Camera
  var body: some View {
    let fields = (camera.timecode ?? "").split(whereSeparator: { !$0.isNumber }).map(String.init)
    return HStack(spacing: 3) {
      ForEach(fields.indices, id: \.self) { index in
        if index > 0 { Text("/").font(.title3).foregroundStyle(.tertiary).offset(y: 6) }
        VStack(spacing: 3) {
          Text(["HOURS", "MINS", "SECS", "FRAMES"][index % 4]).font(.system(size: 9, weight: .bold))
            .foregroundStyle(.secondary)
          Digits(fields[index], height: 24)
        }.frame(maxWidth: .infinity)
      }
    }
  }
}
