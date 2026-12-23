import Foundation

// Print dialogs hand over a spool file in a temporary folder.
func isTemporary(_ path: String) -> Bool {
  ["/tmp/", "/private/tmp/", "/var/folders/", "/private/var/folders/"].contains { path.hasPrefix($0) }
}

// A spool file's name may mean nothing, so the title inside the PDF is used instead.
func displayName(path: String, title: String?) -> String {
  let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
  guard isTemporary(path), let title else { return name }
  // The name is also suggested as a file name when saving.
  let words = title.components(separatedBy: CharacterSet(charactersIn: "/:").union(.controlCharacters))
    .joined(separator: " ").split(separator: " ").joined(separator: " ")
  return words.isEmpty ? name : String(words.prefix(120))
}
