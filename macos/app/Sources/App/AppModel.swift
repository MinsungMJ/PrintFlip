import AppKit
import CVPrint
import Combine
import UniformTypeIdentifiers

// State lives here in @Published rather than in views' @State.
@MainActor
final class AppModel: ObservableObject {
  @Published var settings = Settings() { didSet { if settings != oldValue { updatePlan() } } }
  @Published var printer = "" { didSet { if printer != oldValue { checkDriver() } } }
  @Published var color = ColorChoice.color
  @Published var quality = Quality.automatic

  @Published private(set) var printers: [String] = []
  @Published private(set) var hasDriverOptions = false
  @Published private(set) var source: PDFSource?
  @Published private(set) var documentName = ""
  @Published private(set) var plan: Plan?
  @Published private(set) var problem: String?  // why there is no plan
  @Published private(set) var stage: PrintJob.Stage?
  @Published var preview = 0

  private var job: PrintJob?
  private let spooler = Spooler()

  var isPrinting: Bool { stage != nil }
  var canPrint: Bool { plan != nil && !printer.isEmpty && !isPrinting }
  // A job is unfinished while it is being sent or its backs are still to come.
  var hasUnfinishedJob: Bool {
    switch stage {
    case .sending, .reload: return true
    default: return false
    }
  }

  func loadPrinters() {
    let spooler = self.spooler
    DispatchQueue.global().async {
      let found = (try? spooler.printers()) ?? []
      DispatchQueue.main.async {
        self.printers = found
        if !found.contains(self.printer) {
          self.printer = found.first { $0.contains("G1910") } ?? found.first ?? ""
        }
      }
    }
  }

  private func checkDriver() {
    let spooler = self.spooler, name = printer
    hasDriverOptions = false
    DispatchQueue.global().async {
      let known = !name.isEmpty && spooler.hasDriverOptions(name)
      DispatchQueue.main.async { if name == self.printer { self.hasDriverOptions = known } }
    }
  }

  // MARK: Document

  func chooseFile() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.pdf]
    if panel.runModal() == .OK, let url = panel.url { open(url) }
  }

  func open(_ url: URL) {
    guard !isPrinting else { return showError("You can’t open another document while printing. Try again when it has finished.") }
    do {
      // Kept in memory: files handed over by a print dialog may disappear.
      let opened = try PDFSource(data: try Data(contentsOf: url))
      source = opened
      documentName = displayName(path: url.path, title: opened.title)
      preview = 0
      // Ranges belong to the previous document.
      settings.pages = ""
      settings.sheets = ""
      updatePlan()
      if !isTemporary(url.path) { NSDocumentController.shared.noteNewRecentDocumentURL(url) }
    } catch {
      showError("\(url.lastPathComponent)\n" + message(of: error))
    }
  }

  private func updatePlan() {
    guard let source else { return }
    do {
      plan = try makePlan(pageSizes: source.pageSizes, settings: settings)
      problem = nil
    } catch {
      plan = nil
      problem = message(of: error)
    }
    preview = max(0, min(preview, (plan?.sides.count ?? 1) - 1))
  }

  func savePDF() {
    guard let source, let plan else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.pdf]
    panel.nameFieldStringValue = documentName + "-printflip.pdf"
    if plan.duplex { panel.message = "Fronts and backs are saved as separate files ending in -front.pdf and -back.pdf." }
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      guard plan.duplex else { return try source.write(plan, order: plan.fronts, rotate: false, to: url) }
      let base = url.deletingPathExtension()
      let folder = base.deletingLastPathComponent(), name = base.lastPathComponent
      let front = folder.appendingPathComponent(name + "-front.pdf")
      let back = folder.appendingPathComponent(name + "-back.pdf")
      // The panel only asked about the name without the suffix.
      let existing = [front, back].filter { FileManager.default.fileExists(atPath: $0.path) }
      if !existing.isEmpty {
        let names = existing.map(\.lastPathComponent).joined(separator: ", ")
        guard confirm("Replace the existing files?", names, button: "Replace") else { return }
      }
      if !plan.fronts.isEmpty { try source.write(plan, order: plan.fronts, rotate: false, to: front) }
      if !plan.backs.isEmpty { try source.write(plan, order: plan.backs, rotate: plan.rotateBacks, to: back) }
    } catch {
      showError(message(of: error))
    }
  }

  // MARK: Printing

  func startPrinting() {
    guard canPrint, let source, let plan else { return }
    // The sheets are laid out already, so turn off CUPS's own pages-per-sheet.
    var options = ["PageSize=" + plan.paper.rawValue, "number-up=1"]
    if hasDriverOptions {
      options += ["ColorModel=" + color.rawValue, "Resolution=" + quality.rawValue]
    }
    let data = source.data
    let job = PrintJob(
      plan: plan, printer: printer, title: documentName, options: options, spooler: spooler,
      write: { order, rotate, file in
        // PDFKit documents are not thread-safe, so this thread opens its own.
        try PDFSource(data: data).write(plan, order: order, rotate: rotate, to: file)
      },
      report: { stage in
        DispatchQueue.main.async { self.stage = stage }
      })
    self.job = job
    stage = .sending(plan.duplex ? (plan.fronts.isEmpty ? .backs : .fronts) : .all)
    DispatchQueue.global().async { job.start() }
  }

  func continueWithBacks() {
    guard stage == .reload, let job else { return }
    stage = .sending(.backs)
    DispatchQueue.global().async { job.printBacks() }
  }

  func cancelPrinting() {
    guard let job else { return }
    if stage == .reload { return closePrinting() }  // nothing is queued
    DispatchQueue.global().async { job.cancel() }
  }

  func closePrinting() {
    job = nil
    stage = nil
  }

  // MARK: Messages

  private func message(of error: Error) -> String {
    (error as? AppError)?.message ?? error.localizedDescription
  }

  func showError(_ text: String) {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = "The action could not be completed"
    alert.informativeText = text
    _ = alert.runModal()
  }

  func confirm(_ title: String, _ text: String, button: String) -> Bool {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = text
    alert.addButton(withTitle: button)
    alert.addButton(withTitle: "Cancel")
    return alert.runModal() == .alertFirstButtonReturn
  }
}
