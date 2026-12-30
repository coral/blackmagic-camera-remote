import AppKit
import CameraCore
import PanelKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SetupPage: View {
  let camera: Camera
  @Bindable var ui: Presentation
  @State private var address = ""
  @State private var name = ""
  @State private var selected: String?
  @State private var login = SMAppService.mainApp.status
  @FocusState private var naming: Bool

  private var product: JSON { camera.obj(Endpoint.product) }

  var body: some View {
    VStack(spacing: 12) {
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
        Menu(camera.devices.first(where: { $0.value == camera.address })?.key ?? "Select Camera") {
          ForEach(camera.devices.keys.sorted(), id: \.self) { device in
            Button(device) {
              if let host = camera.devices[device] {
                address = host
                connect()
              }
            }
          }
        }.disabled(camera.devices.isEmpty)
      }
      if let model = product.text("productName") {
        HStack {
          Text(model).lineLimit(1)
          Spacer()
          Text(product.text("softwareVersion") ?? "").monospacedDigit()
        }
      }
      Rule()
      if camera.connected && camera.data[Endpoint.presets] != nil {
        scenes
      } else {
        Spacer()
      }
      Rule()
      HStack {
        if Bundle.main.bundleURL.pathExtension == "app" {
          if login == .requiresApproval {
            Key(title: "LOGIN ITEMS", width: 104) { SMAppService.openSystemSettingsLoginItems() }
          } else {
            Toggle("Launch at Login", isOn: Binding(get: { login == .enabled }, set: changeLogin))
          }
        }
        Spacer()
        Key(title: "QUIT") { NSApp.terminate(nil) }
      }
    }
    .controlSize(.small)
    .padding(.vertical, 12)
    .onAppear {
      address = camera.address
      login = SMAppService.mainApp.status
      if ui.store {
        ui.store = false
        naming = true
      }
    }
    .onChange(of: camera.address) { _, host in
      address = host
      selected = nil
      name = ""
    }
    .onChange(of: camera.presets) { _, files in
      if let selected, !files.contains(selected) { self.selected = nil }
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in
      login = SMAppService.mainApp.status
    }
  }

  private var scenes: some View {
    VStack(spacing: 10) {
      HStack {
        Text("SCENE FILES").tracking(1).foregroundStyle(.secondary)
        Spacer()
        Text("\(camera.presets.count)").monospacedDigit()
      }
      ScrollView {
        VStack(spacing: 1) {
          ForEach(Array(camera.presets.enumerated()), id: \.element) { i, file in
            Button {
              selected = file
              name = SceneFile.title(file)
            } label: {
              HStack {
                Text(String(format: "%02d", i + 1)).foregroundStyle(.secondary)
                Text(SceneFile.title(file)).lineLimit(1)
                Spacer()
                if camera.activePreset == file { Circle().fill(.green).frame(width: 6, height: 6) }
              }
              .font(.system(size: 12, design: .monospaced))
              .padding(.horizontal, 9)
              .frame(height: 26)
              .background(selected == file ? Color.orange.opacity(0.25) : Color.clear)
              .contentShape(Rectangle())
            }.buttonStyle(.plain)
          }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(.black.opacity(0.37), in: RoundedRectangle(cornerRadius: 4))
      HStack {
        TextField("Scene name", text: $name).focused($naming).onSubmit(save)
        Key(title: "STORE", width: 68, action: save)
          .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
      HStack {
        Key(title: "RECALL", width: 72) {
          if let selected { camera.recall(selected) }
        }.disabled(selected == nil || camera.activePreset == nil)
        Spacer()
        Key(title: "IMPORT", width: 72, action: importScene)
        Spacer()
        Key(title: "EXPORT", width: 72, action: exportScene).disabled(selected == nil)
        Spacer()
        Key(title: "DELETE", width: 72) {
          if let selected, confirm("Delete", selected) {
            camera.delete(selected)
            name = ""
          }
        }.disabled(selected == nil)
      }
    }
  }

  private func connect() {
    camera.connect(address.trimmingCharacters(in: .whitespacesAndNewlines))
  }

  private func changeLogin(_ enabled: Bool) {
    do {
      if enabled {
        try SMAppService.mainApp.register()
      } else {
        try SMAppService.mainApp.unregister()
      }
    } catch { camera.error = error.localizedDescription }
    login = SMAppService.mainApp.status
  }

  private func confirm(_ verb: String, _ file: String) -> Bool {
    let alert = NSAlert()
    alert.messageText = "\(verb) “\(SceneFile.title(file))”?"
    alert.addButton(withTitle: "Cancel")
    alert.addButton(withTitle: verb).hasDestructiveAction = true
    ui.modal = true
    defer { ui.modal = false }
    return alert.runModal() == .alertSecondButtonReturn
  }

  private func mayWrite(_ file: String) -> Bool {
    let existing = camera.presets.first { $0.caseInsensitiveCompare(file) == .orderedSame }
    return existing.map { confirm("Overwrite", $0) } ?? true
  }

  private func save() {
    let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty else { return }
    let file = SceneFile.named(title)
    if mayWrite(file) {
      camera.save(file)
      naming = false
    }
  }

  private func choose(_ panel: NSSavePanel) -> URL? {
    panel.allowedContentTypes = [UTType(filenameExtension: "cset") ?? .data]
    ui.modal = true
    defer { ui.modal = false }
    return panel.runModal() == .OK ? panel.url : nil
  }

  private func importScene() {
    guard let url = choose(NSOpenPanel()) else { return }
    let file = SceneFile.named(url.lastPathComponent)
    guard mayWrite(file) else { return }
    do {
      camera.upload(file, try Data(contentsOf: url))
    } catch { camera.error = error.localizedDescription }
  }

  private func exportScene() {
    guard let selected else { return }
    let panel = NSSavePanel()
    panel.nameFieldStringValue = selected
    guard let url = choose(panel) else { return }
    Task {
      do {
        let bytes = try await camera.download(selected)
        try bytes.write(to: url, options: .atomic)
      } catch { camera.error = error.localizedDescription }
    }
  }
}
