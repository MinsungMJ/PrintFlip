// Runs one print job: a single pass, or fronts, a pause to reload, then backs.
import Foundation

final class PrintJob: @unchecked Sendable {
  enum Side: Equatable { case all, fronts, backs }
  enum Stage: Equatable {
    case sending(Side)
    case reload  // fronts have left the queue; waiting for the user
    case finished
    case cancelled
    case failed(String)
  }

  // Writes the given sides as a PDF, one page each.
  typealias Writer = @Sendable (_ order: [Int], _ rotate: Bool, _ file: URL) throws -> Void

  private let plan: Plan
  private let printer: String
  private let title: String
  private let options: [String]
  private let spooler: Spooler
  private let write: Writer
  private let report: @Sendable (Stage) -> Void
  private let pollInterval: TimeInterval

  private let lock = NSLock()
  private var activeJob: String?
  private var isCancelled = false

  init(plan: Plan, printer: String, title: String, options: [String], spooler: Spooler = Spooler(),
       pollInterval: TimeInterval = 1, write: @escaping Writer,
       report: @escaping @Sendable (Stage) -> Void) {
    self.plan = plan
    self.printer = printer
    self.title = title
    self.options = options
    self.spooler = spooler
    self.pollInterval = pollInterval
    self.write = write
    self.report = report
  }

  // Both block until the pass has left the queue. Call them off the main thread.
  func start() {
    if !plan.duplex {
      send(plan.fronts, rotate: false, side: .all, then: .finished)
    } else if plan.fronts.isEmpty {
      printBacks()
    } else {
      send(plan.fronts, rotate: false, side: .fronts, then: plan.backs.isEmpty ? .finished : .reload)
    }
  }

  func printBacks() {
    send(plan.backs, rotate: plan.rotateBacks, side: .backs, then: .finished)
  }

  // Safe from any thread, also while start or printBacks is running.
  func cancel() {
    lock.lock()
    isCancelled = true
    let job = activeJob
    lock.unlock()
    if let job { spooler.cancel(job) }
  }

  private func send(_ order: [Int], rotate: Bool, side: Side, then next: Stage) {
    report(.sending(side))
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("printflip-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    do {
      try FileManager.default.createDirectory(
        at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      let file = folder.appendingPathComponent("job.pdf")
      try write(order, rotate, file)
      if cancelled { return report(.cancelled) }

      let suffix = side == .fronts ? " (fronts)" : side == .backs ? " (backs)" : ""
      let job = try spooler.submit(file, printer: printer, title: title + suffix, options: options)
      lock.lock()
      activeJob = job
      let cancelledMeanwhile = isCancelled
      lock.unlock()
      if cancelledMeanwhile { spooler.cancel(job) }

      while try spooler.isQueued(job, printer: printer) { Thread.sleep(forTimeInterval: pollInterval) }
      lock.lock()
      activeJob = nil
      lock.unlock()
      report(cancelled ? .cancelled : next)
    } catch let error as AppError {
      report(.failed(error.message))
    } catch {
      report(.failed(error.localizedDescription))
    }
  }

  private var cancelled: Bool {
    lock.lock()
    defer { lock.unlock() }
    return isCancelled
  }
}
