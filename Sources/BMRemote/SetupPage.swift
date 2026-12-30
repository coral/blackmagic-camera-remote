import CameraCore
import PanelKit
import ServiceManagement
import SwiftUI

struct SetupPage: View {
  let camera: Camera
  let watcher: ClipWatcher
  let ui: Presentation
  @State private var address = ""

  var body: some View {
    VStack(spacing: 12) {
      network
      Rule()
      TransferSettings(camera: camera, watcher: watcher, ui: ui)
      Rule()
      SceneLibrary(camera: camera, ui: ui)
      Rule()
      HStack {
        if Bundle.main.bundleURL.pathExtension == "app" { LoginToggle(camera: camera) }
        Spacer()
        Key(title: "QUIT") { NSApp.terminate(nil) }
      }
    }
    .controlSize(.small)
    .padding(.vertical, 12)
    .onAppear { address = camera.address }
    .onChange(of: camera.address) { address = $1 }
  }

  @ViewBuilder private var network: some View {
    HStack {
      Text("NETWORK").tracking(1).foregroundStyle(.secondary)
      Spacer()
      Text(camera.connected ? "CONNECTED" : "OFFLINE")
        .foregroundStyle(camera.connected ? Color.green : .orange)
    }
    HStack {
      TextField("IP / hostname", text: $address).onSubmit(connect)
      Key(title: "CONNECT", width: 68, action: connect)
    }
    HStack {
      Text("BONJOUR")
      Menu(camera.devices.first { $0.value == camera.address }?.key ?? "Select Camera") {
        ForEach(camera.devices.sorted { $0.key < $1.key }, id: \.key) { name, host in
          Button(name) {
            address = host
            connect()
          }
        }
      }
      .disabled(camera.devices.isEmpty)
    }
    let product = camera.obj(Endpoint.product)
    if let model = product.text("productName") {
      HStack {
        Text(model).lineLimit(1)
        Spacer()
        Text(product.text("softwareVersion") ?? "").monospacedDigit()
      }
    }
  }

  private func connect() {
    camera.connect(address.trimmingCharacters(in: .whitespacesAndNewlines))
  }
}

/// Opens the app at login. Only an app bundle can register for it.
private struct LoginToggle: View {
  let camera: Camera
  @State private var status = SMAppService.mainApp.status

  var body: some View {
    Group {
      if status == .requiresApproval {
        Key(title: "LOGIN ITEMS", width: 104) { SMAppService.openSystemSettingsLoginItems() }
      } else {
        Toggle("Launch at Login", isOn: Binding(get: { status == .enabled }, set: change))
      }
    }
    .onAppear(perform: refresh)
    // The user may return from changing it in System Settings.
    .onReceive(
      NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
    ) { _ in refresh() }
  }

  private func refresh() { status = SMAppService.mainApp.status }

  private func change(_ enabled: Bool) {
    do {
      if enabled {
        try SMAppService.mainApp.register()
      } else {
        try SMAppService.mainApp.unregister()
      }
    } catch { camera.error = error.localizedDescription }
    refresh()
  }
}
