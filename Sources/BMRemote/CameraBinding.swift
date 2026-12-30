import CameraCore
import SwiftUI

extension Camera {
  /// Binds one number of a property. It reads the current value every time, so
  /// input that arrives faster than the view updates adds up.
  func binding(_ path: String, _ key: String, default value: Double) -> Binding<Double> {
    Binding(
      get: { self.obj(path).num(key) ?? value },
      set: { self.put(path, [key: $0]) })
  }
}
