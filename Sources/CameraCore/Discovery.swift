import Foundation

@MainActor
final class Discovery: NSObject, @preconcurrency NetServiceBrowserDelegate,
  @preconcurrency NetServiceDelegate
{
  private let browser = NetServiceBrowser()
  private var services: [NetService] = []
  /// Called with a service name, its address, and the camera's ID. The address
  /// is nil when the service disappears.
  var update: ((String, String?, String?) -> Void)?

  // A key without a value becomes NSNull in Foundation's [String: Data]
  // dictionary. Parse the length-prefixed records to handle bare keys.
  nonisolated static func txt(_ data: Data) -> [String: String] {
    var remaining = data[...]
    var fields: [String: String] = [:]
    while let length = remaining.popFirst(), remaining.count >= Int(length) {
      let field = String(decoding: remaining.prefix(Int(length)), as: UTF8.self)
      remaining = remaining.dropFirst(Int(length))
      if let equals = field.firstIndex(of: "=") {
        fields[field[..<equals].lowercased()] = String(field[field.index(after: equals)...])
      }
    }
    return fields
  }

  func start() {
    browser.delegate = self
    browser.searchForServices(ofType: "_http._tcp.", inDomain: "local.")
  }

  func stop() {
    browser.stop()
    services = []
  }

  func netServiceBrowser(
    _ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool
  ) {
    services.append(service)
    service.delegate = self
    service.resolve(withTimeout: 5)
  }

  func netServiceBrowser(
    _ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool
  ) {
    services.removeAll { $0 == service }
    update?(service.name, nil, nil)
  }

  func netServiceDidResolveAddress(_ sender: NetService) {
    guard services.contains(sender), let name = sender.hostName,
      let record = sender.txtRecordData()
    else { return }
    let fields = Self.txt(record)
    guard fields["capabilities"]?.contains("cameraControl") == true else { return }
    let host = name.trimmingCharacters(in: CharacterSet(charactersIn: "."))
    update?(sender.name, sender.port == 80 ? host : "\(host):\(sender.port)", fields["unique id"])
  }
}
