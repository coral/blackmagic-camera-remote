import Foundation

/// Scene files are the camera's presets, stored as "name.cset".
public enum SceneFile {
  private static let suffix = ".cset"
  private static let forbidden = CharacterSet(charactersIn: "\"/:*?<>|\\")
    .union(.controlCharacters)

  public static func title(_ file: String) -> String {
    file.lowercased().hasSuffix(suffix) ? String(file.dropLast(suffix.count)) : file
  }

  public static func named(_ title: String) -> String { self.title(title) + suffix }

  static func path(_ name: String) throws -> String {
    Endpoint.presets + "/" + (try validated(name))
  }

  static func validated(_ name: String) throws -> String {
    let file = name.lowercased().hasSuffix(suffix) ? name : name + suffix
    guard !title(file).isEmpty, file.rangeOfCharacter(from: forbidden) == nil else {
      throw InvalidSceneName()
    }
    return file
  }
}

struct InvalidSceneName: LocalizedError {
  var errorDescription: String? {
    "A scene name can’t be empty or contain \" / \\ : * ? < > |"
  }
}
