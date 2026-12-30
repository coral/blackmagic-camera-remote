import AppKit
import CameraCore
import PanelKit
import SwiftUI
import UniformTypeIdentifiers

/// Stores, recalls, imports and exports the camera's scene files.
struct SceneLibrary: View {
  let camera: Camera
  let ui: Presentation
  @State private var name = ""
  @State private var selected: String?
  @FocusState private var naming: Bool

  private var title: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  var body: some View {
    // Always present, so that a name being typed survives a short disconnect.
    VStack(spacing: 10) {
      if camera.connected && camera.data[Endpoint.presets] != nil {
        HStack {
          Text("SCENE FILES").tracking(1).foregroundStyle(.secondary)
          Spacer()
          Text("\(camera.presets.count)").monospacedDigit()
        }
        list
        HStack {
          TextField("Scene name", text: $name).focused($naming).onSubmit(save)
          Key(title: "STORE", width: 68, action: save).disabled(title.isEmpty)
        }
        actions
      } else {
        Spacer()
      }
    }
    .onAppear {
      if ui.store {
        ui.store = false
        naming = true
      }
    }
    .onChange(of: camera.address) {
      selected = nil
      name = ""
    }
    .onChange(of: camera.presets) { _, files in
      if let selected, !files.contains(selected) { self.selected = nil }
    }
  }

  private var list: some View {
    ScrollView {
      VStack(spacing: 1) {
        ForEach(Array(camera.presets.enumerated()), id: \.element) { index, file in
          Button {
            selected = file
            name = SceneFile.title(file)
          } label: {
            HStack {
              Text(String(format: "%02d", index + 1)).foregroundStyle(.secondary)
              Text(SceneFile.title(file)).lineLimit(1)
              Spacer()
              if camera.activePreset == file { Circle().fill(.green).frame(width: 6, height: 6) }
            }
            .font(.system(size: 12, design: .monospaced))
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(selected == file ? Color.orange.opacity(0.25) : .clear)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(.black.opacity(0.37), in: RoundedRectangle(cornerRadius: 4))
  }

  private var actions: some View {
    HStack {
      Key(title: "RECALL", width: 72) {
        if let selected { camera.recall(selected) }
      }
      .disabled(selected == nil || camera.activePreset == nil)
      Spacer()
      Key(title: "IMPORT", width: 72, action: importScene)
      Spacer()
      Key(title: "EXPORT", width: 72, action: exportScene).disabled(selected == nil)
      Spacer()
      Key(title: "DELETE", width: 72, action: deleteScene).disabled(selected == nil)
    }
  }

  private func save() {
    guard !title.isEmpty else { return }
    let file = SceneFile.named(title)
    if mayWrite(file) {
      camera.save(file)
      naming = false
    }
  }

  private func deleteScene() {
    guard let selected, confirm("Delete", selected) else { return }
    camera.delete(selected)
    name = ""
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
        try await camera.download(selected).write(to: url, options: .atomic)
      } catch { camera.error = error.localizedDescription }
    }
  }

  /// Asks before replacing a scene, including one whose name differs only in case.
  private func mayWrite(_ file: String) -> Bool {
    let existing = camera.presets.first { $0.caseInsensitiveCompare(file) == .orderedSame }
    return existing.map { confirm("Overwrite", $0) } ?? true
  }

  private func confirm(_ verb: String, _ file: String) -> Bool {
    let alert = NSAlert()
    alert.messageText = "\(verb) “\(SceneFile.title(file))”?"
    alert.addButton(withTitle: "Cancel")
    alert.addButton(withTitle: verb).hasDestructiveAction = true
    return ui.present(alert.runModal) == .alertSecondButtonReturn
  }

  private func choose(_ panel: NSSavePanel) -> URL? {
    panel.allowedContentTypes = [UTType(filenameExtension: "cset") ?? .data]
    return ui.present(panel.runModal) == .OK ? panel.url : nil
  }
}
