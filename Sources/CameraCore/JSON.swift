import Foundation

/// A decoded JSON object. Camera models report different fields, so responses
/// stay untyped and are read through these accessors.
public typealias JSON = [String: Any]

extension Dictionary where Key == String, Value == Any {
  public func num(_ key: String) -> Double? { (self[key] as? NSNumber)?.doubleValue }
  public func nums(_ key: String) -> [Double] {
    (self[key] as? [NSNumber] ?? []).map(\.doubleValue)
  }
  public func int(_ key: String) -> Int? { self[key] as? Int }
  public func text(_ key: String) -> String? { self[key] as? String }
  public func object(_ key: String) -> JSON { self[key] as? JSON ?? [:] }
  public func yes(_ key: String) -> Bool { self[key] as? Bool == true }

  /// Cameras send "normalised", but the audio schema documents "normalized".
  public var normalised: Double? { num("normalised") ?? num("normalized") }
}
