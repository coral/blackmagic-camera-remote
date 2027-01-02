import CameraCore
import PanelKit
import SwiftUI

/// The panel: status, the selected page, transport, and page keys.
struct Console: View {
  let camera: Camera
  let watcher: ClipWatcher
  let ui: Presentation

  private var pages: [Page] {
    Page.allCases.filter {
      switch $0 {
      case .camera, .setup: true
      case .color: camera.data.keys.contains(where: Endpoint.isColorCorrection)
      case .audio: camera.audioChannels > 0
      case .format: camera.formatSelection != nil
      }
    }
  }

  var body: some View {
    let pages = pages
    // Keep the selection while its page is missing, to return after reconnecting.
    let page = pages.contains(ui.page) ? ui.page : .camera
    let size = RemotePanel.size(withTransfers: watcher.enabled)
    VStack(spacing: 0) {
      if watcher.enabled {
        TransferBar(watcher: watcher).frame(width: 328, height: 28)
        Rule()
      }
      header.frame(width: 328, height: 24)
      Rule()
      content(page)
        .frame(width: 336, height: 494)

      Rule()
      transport.frame(width: 328, height: 62)
      Rule()
      HStack(spacing: 7) {
        ForEach(pages, id: \.self) { item in
          Button {
            ui.page = item
          } label: {
            Text(item.rawValue).frame(maxWidth: .infinity, minHeight: 29)
          }
          .buttonStyle(KeyStyle(lit: page == item))
        }
      }
      .frame(width: 332, height: 40)
    }
    .font(.system(size: 11, weight: .semibold))
    .foregroundStyle(.white)
    .frame(width: size.width, height: size.height)
    .background(
      LinearGradient(
        colors: [Color(white: 0.24), Color(white: 0.155), Color(white: 0.12)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
    )
    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.16)))
    .clipShape(RoundedRectangle(cornerRadius: 12))
    .environment(\.colorScheme, .dark)
  }

  private var header: some View {
    HStack(spacing: 8) {
      Circle().fill(camera.connected ? Color.green : .orange)
        .frame(width: 7, height: 7)
        .shadow(color: camera.connected ? .green : .orange, radius: 3)
      Text((camera.name ?? camera.address).uppercased()).tracking(1).lineLimit(1)
      Spacer()
      Button {
        ui.pinned.toggle()
      } label: {
        Image(systemName: ui.pinned ? "pin.fill" : "pin")
          .foregroundStyle(ui.pinned ? Color.orange : .white)
          .frame(width: 26, height: 22)
      }
      .buttonStyle(.plain)
      .help(ui.pinned ? "Unpin panel" : "Pin panel")
      .accessibilityLabel(ui.pinned ? "Unpin panel" : "Pin panel")
    }
  }

  @ViewBuilder private func content(_ page: Page) -> some View {
    if page == .setup {
      SetupPage(camera: camera, watcher: watcher, ui: ui)
    } else if !camera.connected {
      VStack(spacing: 16) {
        Text("OFFLINE").foregroundStyle(.secondary)
        Key(title: "RECONNECT", width: 98) { camera.connect(camera.address) }
      }
    } else {
      switch page {
      case .camera: Dashboard(camera: camera, ui: ui)
      case .color: ColorPage(camera: camera)
      case .audio: AudioPage(camera: camera)
      case .format:
        if let active = camera.formatSelection {
          FormatPage(camera: camera, active: active).id(active)
        }
      case .setup: EmptyView()
      }
    }
  }

  @ViewBuilder private var errorMessage: some View {
    if let message = camera.error {
      Button {
        camera.error = nil
      } label: {
        HStack {
          Text(message).lineLimit(3)
          Spacer()
          Image(systemName: "xmark")
        }
        .padding(8)
        .background(.black, in: RoundedRectangle(cornerRadius: 5))
        .foregroundStyle(.orange)
      }
      .buttonStyle(.plain)
    }
  }

  private var transport: some View {
    HStack(spacing: 14) {
      if camera.error != nil {
        errorMessage
      } else if ui.visible {
        Timecode(camera: camera)
      }
      Spacer(minLength: 0)
      if let recording = camera.recording {
        Button {
          camera.record(!recording)
        } label: {
          HStack(spacing: 5) {
            Image(systemName: recording ? "stop.fill" : "circle.fill")
              .foregroundStyle(recording ? Color.white : .red)
            Text(recording ? "STOP" : "REC")
          }
          .frame(width: 69, height: 40)
        }
        .buttonStyle(KeyStyle(lit: recording, color: .red))
        .disabled(!camera.canRecord(!recording))
      }
    }
  }
}

/// Separate from Console so that only this view updates with every frame.
private struct Timecode: View {
  let camera: Camera
  private static let labels = ["HOURS", "MINS", "SECS", "FRAMES"]

  var body: some View {
    let clock = camera.displayClock
    if clock.running {
      TimelineView(.animation(minimumInterval: 1.0 / 60)) { _ in
        readout(clock.display())
      }
    } else {
      readout(clock.display())
    }
  }

  private func readout(_ text: String?) -> some View {
    let fields = (text ?? "").split { !$0.isNumber }.map(String.init)
    return HStack(spacing: 3) {
      ForEach(fields.indices, id: \.self) { index in
        if index > 0 {
          Text("/").font(.title3).foregroundStyle(.tertiary).offset(y: 6)
        }
        VStack(spacing: 3) {
          Text(Self.labels[index % Self.labels.count])
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(.secondary)
          Digits(fields[index], height: 24)
        }
        .frame(maxWidth: .infinity)
      }
    }
  }
}
