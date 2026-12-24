// Talks to CUPS through its command line tools.
import Foundation

struct CommandResult {
  var status: Int32
  var output: String
  var error: String
}

typealias CommandRunner = @Sendable (_ tool: String, _ arguments: [String]) throws -> CommandResult

@Sendable func runCommand(_ tool: String, _ arguments: [String]) throws -> CommandResult {
  let process = Process()
  process.executableURL = URL(fileURLWithPath: "/usr/bin/" + tool)
  process.arguments = arguments
  let output = Pipe(), error = Pipe()
  process.standardInput = FileHandle.nullDevice
  process.standardOutput = output
  process.standardError = error
  try process.run()
  // These tools print little to stderr, so reading one pipe after the other cannot block.
  let out = output.fileHandleForReading.readDataToEndOfFile()
  let err = error.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return CommandResult(status: process.terminationStatus, output: String(decoding: out, as: UTF8.self),
    error: String(decoding: err, as: UTF8.self))
}

enum ColorChoice: String, CaseIterable { case color = "RGB", gray = "Gray" }
enum Quality: String, CaseIterable { case automatic = "601x600dpi", draft = "300dpi", high = "600dpi" }

// Never picks just any printer: lpstat also lists those of other people on the network.
// `last` is the printer that was selected last, if any.
func choosePrinter(last: String, from printers: [String], systemDefault: String?) -> String {
  if printers.contains(last) { return last }
  // That printer is gone, so the user has to choose, however often the list is refreshed.
  guard last.isEmpty else { return "" }
  if let ours = printers.first(where: { $0.contains("G1910") }) { return ours }
  return printers.first { $0 == systemDefault } ?? ""
}

struct Spooler: Sendable {
  var run: CommandRunner = runCommand

  func printers() throws -> [String] {
    let result = try run("lpstat", ["-e"])
    return result.output.split(whereSeparator: \.isNewline).map(String.init)
  }

  func defaultPrinter() -> String? {
    // "system default destination: NAME"; only the name is the same in every language.
    guard let result = try? run("lpstat", ["-d"]), result.status == 0 else { return nil }
    return result.output.split(whereSeparator: { " :\n".contains($0) }).last.map(String.init)
  }

  // True for queues that use our G1910 driver and so know its color and quality names.
  func hasDriverOptions(_ printer: String) -> Bool {
    guard let text = try? run("lpoptions", ["-p", printer, "-l"]).output else { return false }
    let words = Set(text.split(whereSeparator: { " *\n".contains($0) }).map(String.init))
    return ColorChoice.allCases.allSatisfy { words.contains($0.rawValue) }
      && Quality.allCases.allSatisfy { words.contains($0.rawValue) }
  }

  // Returns the job name, such as "Canon_G1910-12".
  func submit(_ file: URL, printer: String, title: String, options: [String]) throws -> String {
    let arguments = ["-d", printer, "-t", title] + options.flatMap { ["-o", $0] } + [file.path]
    let result = try run("lp", arguments)
    // The sentence around the job name depends on the system language.
    let pattern = NSRegularExpression.escapedPattern(for: printer) + "-[0-9]+"
    guard result.status == 0, let job = result.output.range(of: pattern, options: .regularExpression) else {
      let reason = result.error.trimmingCharacters(in: .whitespacesAndNewlines)
      throw AppError("The job could not be sent to the printer." + (reason.isEmpty ? "" : "\n" + reason))
    }
    return String(result.output[job])
  }

  func isQueued(_ job: String, printer: String) throws -> Bool {
    let result = try run("lpstat", ["-o", printer])
    guard result.status == 0 else { throw AppError("The printer status could not be read: \(printer)") }
    return result.output.split(whereSeparator: \.isNewline).contains {
      $0.split(separator: " ").first.map(String.init) == job
    }
  }

  func cancel(_ job: String) { _ = try? run("cancel", [job]) }
}
