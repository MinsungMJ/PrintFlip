import AppKit
import SwiftUI

@main
enum PrintFlipApp {
  @MainActor static let delegate = AppDelegate()

  @MainActor static func main() {
    if CommandLine.arguments.contains("--self-test") { exit(selfTest() ? 0 : 1) }
    if CommandLine.arguments.contains("--add-to-print-menu") {
      do {
        try addToPrintMenu()
        exit(0)
      } catch {
        print((error as? AppError)?.message ?? error.localizedDescription)
        exit(1)
      }
    }
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    app.delegate = delegate
    app.run()
  }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
  private let model = AppModel()
  private var window: NSWindow?

  func applicationWillFinishLaunching(_ notification: Notification) {
    NSApp.mainMenu = makeMenu()
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 720),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    window.title = "PrintFlip"
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: MainView(model: model))
    window.delegate = self
    window.center()
    window.makeKeyAndOrderFront(nil)
    self.window = window
    NSApp.activate(ignoringOtherApps: true)
    model.loadPrinters()
  }

  func application(_ application: NSApplication, open urls: [URL]) {
    guard let url = urls.first else { return }
    // Sent from another app's print dialog, so come to the front.
    window?.deminiaturize(nil)
    window?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    model.open(url)
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

  func windowShouldClose(_ sender: NSWindow) -> Bool { mayStop() }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    mayStop() ? .terminateNow : .terminateCancel
  }

  private func mayStop() -> Bool {
    guard model.hasUnfinishedJob else { return true }
    let stop = model.confirm("Printing is not finished",
      "If you quit now, the remaining sides will not be printed. Jobs already sent to the printer will continue.", button: "Quit")
    if stop { model.closePrinting() }  // do not ask again on the way out
    return stop
  }

  // MARK: Menu

  @objc private func openDocument(_ sender: Any?) { model.chooseFile() }
  @objc private func savePDF(_ sender: Any?) { model.savePDF() }
  @objc private func printSheets(_ sender: Any?) { model.startPrinting() }

  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    if item.action == #selector(openDocument(_:)) { return !model.isPrinting }
    if item.action == #selector(savePDF(_:)) { return model.plan != nil && !model.isPrinting }
    if item.action == #selector(printSheets(_:)) { return model.canPrint }
    return true
  }

  private func makeMenu() -> NSMenu {
    let main = NSMenu()
    func add(_ title: String, _ items: [NSMenuItem]) {
      let menu = NSMenu(title: title)
      for entry in items { menu.addItem(entry) }
      let holder = NSMenuItem()
      holder.submenu = menu
      main.addItem(holder)
    }
    func item(_ title: String, _ action: Selector, _ key: String, mine: Bool = false) -> NSMenuItem {
      let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
      if mine { entry.target = self }
      return entry
    }
    add("PrintFlip", [
      item("About PrintFlip", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""),
      .separator(),
      item("Hide PrintFlip", #selector(NSApplication.hide(_:)), "h"),
      item("Quit PrintFlip", #selector(NSApplication.terminate(_:)), "q"),
    ])
    add("File", [
      item("Open…", #selector(openDocument(_:)), "o", mine: true),
      item("Save as PDF…", #selector(savePDF(_:)), "s", mine: true),
      item("Print", #selector(printSheets(_:)), "p", mine: true),
      .separator(),
      item("Close", #selector(NSWindow.performClose(_:)), "w"),
    ])
    // Text fields get copy and paste only through a menu.
    add("Edit", [
      item("Undo", Selector(("undo:")), "z"),
      .separator(),
      item("Cut", #selector(NSText.cut(_:)), "x"),
      item("Copy", #selector(NSText.copy(_:)), "c"),
      item("Paste", #selector(NSText.paste(_:)), "v"),
      item("Select All", #selector(NSText.selectAll(_:)), "a"),
    ])
    return main
  }
}
