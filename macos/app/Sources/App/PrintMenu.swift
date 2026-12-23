// Puts PrintFlip into the PDF menu of every print dialog. macOS lists what is in
// ~/Library/PDF Services and opens the printed document with the chosen app.
import Foundation

let printMenuItem = "Open in PrintFlip"

func addToPrintMenu(
  app: URL = Bundle.main.bundleURL,
  folder: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/PDF Services")
) throws {
  // New macOS versions do not create this folder.
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  let item = folder.appendingPathComponent(printMenuItem)
  if FileManager.default.fileExists(atPath: item.path),
    try item.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile != true {
    throw AppError("\(item.path) is not an alias, so it was left alone.")
  }
  let bookmark = try app.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)
  try URL.writeBookmarkData(bookmark, to: item)
  let target = try URL(resolvingAliasFileAt: item, options: [.withoutUI, .withoutMounting])
  guard target.resolvingSymlinksInPath().path == app.resolvingSymlinksInPath().path else {
    throw AppError("\(item.path) opens \(target.path) instead of \(app.path).")
  }
}
