import AppKit
import CameraCore
import PanelKit
import SwiftUI

/// Turns automatic transfers on and selects their folder, in Setup.
struct TransferSettings: View {
  let camera: Camera
  let watcher: ClipWatcher
  let ui: Presentation

  var body: some View {
    HStack(spacing: 8) {
      Toggle("AUTO TRANSFER", isOn: Binding(get: { watcher.enabled }, set: enable))
        .toggleStyle(.checkbox)
        .disabled(!watcher.enabled && (!camera.connected || camera.recording != false))
      Button(action: choose) {
        HStack(spacing: 5) {
          Image(systemName: "folder")
          Text(watcher.folder?.lastPathComponent ?? "Choose Folder")
            .lineLimit(1).truncationMode(.middle)
          Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 7)
        .frame(height: 23)
      }
      .buttonStyle(KeyStyle())
      .help(watcher.folder?.path ?? "Choose folder")
    }
  }

  private func enable(_ on: Bool) {
    if on && watcher.folder == nil { choose() }
    watcher.enable(on)
  }

  private func choose() {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.canCreateDirectories = true
    panel.directoryURL = watcher.folder
    panel.prompt = "Choose"
    if ui.present(panel.runModal) == .OK, let folder = panel.url { watcher.choose(folder) }
  }
}

/// What the watcher is doing, above the camera header.
struct TransferBar: View {
  let watcher: ClipWatcher

  private var error: String? { watcher.failure ?? watcher.scanError }

  private var tint: Color {
    if error != nil || watcher.filename != nil { return .orange }
    switch watcher.state {
    case .watching: return .green
    case .recording: return .red
    case .finalizing: return .orange
    case .connecting, .offline, .noMedia: return .secondary
    }
  }

  var body: some View {
    let status = error ?? watcher.filename ?? watcher.state.rawValue
    HStack(spacing: 7) {
      Image(systemName: error == nil ? "arrow.down.circle" : "exclamationmark.triangle")
        .foregroundStyle(tint)
      Text(status).lineLimit(1).truncationMode(.middle).help(status)
        .layoutPriority(1)
      Spacer(minLength: 0)
      detail
      if watcher.count > 0 {
        Label("\(watcher.count)", systemImage: "tray.full").help("Transfers remaining")
          .fixedSize()
      }
      Button(action: showInFinder) {
        Image(systemName: "folder").frame(width: 22, height: 22).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .help("Show in Finder")
      .accessibilityLabel("Show in Finder")
    }
    .frame(height: 28)
    .overlay(alignment: .bottom) {
      if watcher.filename != nil {
        ProgressView(value: min(1, max(0, watcher.progress)))
          .progressViewStyle(.linear).controlSize(.mini).tint(.orange)
          .accessibilityLabel("Transfer progress")
      }
    }
    .font(.system(size: 10, weight: .semibold))
  }

  @ViewBuilder private var detail: some View {
    if error != nil {
      Button("RETRY") { watcher.retry() }.buttonStyle(.plain).foregroundStyle(.orange).fixedSize()
    } else if watcher.filename != nil {
      Text(watcher.progress, format: .percent.precision(.fractionLength(0))).monospacedDigit()
        .fixedSize()
    } else if watcher.state == .watching, let last = watcher.lastFile {
      Text(last.lastPathComponent).foregroundStyle(.secondary)
        .lineLimit(1).truncationMode(.middle)
    }
  }

  private func showInFinder() {
    if let file = watcher.lastFile {
      NSWorkspace.shared.activateFileViewerSelecting([file])
    } else if let folder = watcher.folder {
      NSWorkspace.shared.open(folder)
    }
  }
}
