// Runs on macOS and Linux without XCTest; see macos/app/tests/run.sh.
import CVPrint
import Foundation

nonisolated(unsafe) var failures = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
  if !ok { failures += 1; print("FAIL line \(line): \(what)") }
}
func equal<T: Equatable>(_ a: T, _ b: T, line: Int = #line) { check(a == b, "\(a) != \(b)", line: line) }
func fails(_ settings: Settings, pages: Int = 5, line: Int = #line) {
  do { _ = try plan(settings, pages: pages); check(false, "expected an error", line: line) } catch {}
}
func plan(_ s: Settings, pages: Int = 5) throws -> Plan {
  try makePlan(pageSizes: Array(repeating: VPSize(w: 595, h: 842), count: pages), settings: s)
}

// Stands in for CUPS: jobs stay queued for a few polls.
final class FakeCUPS: @unchecked Sendable {
  var calls: [String] = [], printed: [String] = []
  var polls = 0, lpFails = false, onPoll: (() -> Void)?
  private var next = 11
  func run(_ tool: String, _ args: [String]) -> CommandResult {
    calls.append(([tool] + args).joined(separator: " "))
    switch tool {
    case "lp":
      if lpFails { return CommandResult(status: 1, output: "", error: "lp: The printer does not exist.\n") }
      check(FileManager.default.fileExists(atPath: args.last!), "file exists while submitting")
      printed.append(args.last!)
      next += 1
      polls = 2
      return CommandResult(status: 0, output: "요청 ID는 Canon_G1910-\(next)입니다(1개의 파일)\n", error: "")
    case "lpstat":
      onPoll?()
      polls -= 1
      // Job 120 must not be mistaken for job 12.
      let mine = polls >= 0 ? "Canon_G1910-\(next)  me  1024  Wed\n" : ""
      return CommandResult(status: 0, output: "Canon_G1910-\(next)0  me  1024  Wed\n" + mine, error: "")
    case "cancel": polls = 0
    default: break
    }
    return CommandResult(status: 0, output: "", error: "")
  }
}

final class Log: @unchecked Sendable {
  var stages: [PrintJob.Stage] = [], writes: [String] = []
}

func job(_ plan: Plan, _ cups: FakeCUPS, _ log: Log) -> PrintJob {
  PrintJob(plan: plan, printer: "Canon_G1910", title: "doc", options: ["media=A4"],
    spooler: Spooler(run: { cups.run($0, $1) }), pollInterval: 0,
    write: { order, rotate, file in
      log.writes.append("\(order) \(rotate)")
      try Data("x".utf8).write(to: file)
    }, report: { log.stages.append($0) })
}

@main enum CoreTests {
  static func main() throws {
    // Page ranges
    equal(try parsePages(" ", count: 3), [0, 1, 2])
    equal(try parsePages("1-3, 5", count: 5), [0, 1, 2, 4])
    equal(try parsePages("4-", count: 5), [3, 4])
    for bad in ["0", "6", "3-1", "a", "1,,2", "-2", "6-", "1-9", "9999999"] {
      check((try? parsePages(bad, count: 5)) == nil, "accepted \(bad)")
    }

    // Layouts
    var s = Settings()
    equal(try plan(s).fronts, [0, 1, 2, 3, 4])
    s.kind = .nup
    equal(try plan(s).sides.map(\.placements.count), [4, 1])
    s.pages = "2-3"
    equal(try plan(s).pages, [1, 2])
    s = Settings()
    s.kind = .poster
    s.duplex = .longEdge  // ignored for posters
    var p = try plan(s, pages: 1)
    equal(p.sheetCount, 4)
    check(!p.duplex, "poster is single-sided")
    equal(p.sides[0].labels.first?.text, "page 1  row 1  col 1")
    equal(p.sides[3].lines.count, 2)
    s.posterSize = .a2
    equal(try plan(s, pages: 1).sheetCount, 8)
    s.overlapMM = 500
    fails(s)

    // Manual duplex, as confirmed on a G1910
    s = Settings()
    s.duplex = .longEdge
    p = try plan(s)
    equal(p.fronts, [0, 2, 4]); equal(p.backs, [1, 3, -1]); equal(p.rotateBacks, false)
    equal(p.title(ofSide: 3), "Sheet 2, back")
    s.duplex = .shortEdge
    equal(try plan(s).rotateBacks, true)
    s.sheets = "2-"
    p = try plan(s)
    equal(p.fronts, [2, 4]); equal(p.backs, [3, -1])
    s.sides = .backsOnly
    p = try plan(s)
    equal(p.fronts, []); equal(p.backs, [3, -1])
    s.sheets = "4"
    fails(s)
    s = Settings()
    s.duplex = .longEdge
    equal(try plan(s, pages: 1).backs, [])

    // Printing
    var cups = FakeCUPS(), log = Log()
    job(try plan(Settings()), cups, log).start()
    equal(log.stages, [.sending(.all), .finished])
    equal(cups.calls.first?.hasPrefix("lp -d Canon_G1910 -t doc -o media=A4 /"), true)
    check(!FileManager.default.fileExists(atPath: cups.printed[0]), "temporary file is removed")

    cups = FakeCUPS(); log = Log()
    let duplex = job(try plan(s), cups, log)
    duplex.start()
    equal(log.stages, [.sending(.fronts), .reload])
    equal(cups.printed.count, 1)  // backs wait for the user
    duplex.printBacks()
    equal(log.stages, [.sending(.fronts), .reload, .sending(.backs), .finished])
    equal(log.writes, ["[0, 2, 4] false", "[1, 3, -1] false"])

    var one = s
    one.sides = .backsOnly
    cups = FakeCUPS(); log = Log()
    job(try plan(one), cups, log).start()
    equal(log.stages, [.sending(.backs), .finished])
    one.sides = .frontsOnly
    log = Log()
    job(try plan(one), cups, log).start()
    equal(log.stages, [.sending(.fronts), .finished])

    cups = FakeCUPS(); log = Log()
    let cancelled = job(try plan(s), cups, log)
    cups.onPoll = { cancelled.cancel() }
    cancelled.start()
    equal(log.stages, [.sending(.fronts), .cancelled])
    check(cups.calls.contains("cancel Canon_G1910-12"), "cancels the CUPS job")

    cups = FakeCUPS(); log = Log()
    cups.lpFails = true
    job(try plan(s), cups, log).start()
    equal(log.stages.last, .failed("The job could not be sent to the printer.\nlp: The printer does not exist."))

    // What CUPS is told about the sheets
    equal(try plan(Settings()).printOptions, ["PageSize=A4", "number-up=1", "print-scaling=none"])
    s = Settings()
    s.paper = .letter
    s.duplex = .shortEdge
    equal(try plan(s).printOptions, ["PageSize=Letter", "number-up=1", "print-scaling=none", "sides=one-sided"])
    s.kind = .poster
    equal(try plan(s).printOptions.last, "sides=one-sided")
    // Turned backs: a full-size page keeps its place on the paper, others use the printable area.
    s = Settings()
    s.duplex = .longEdge
    equal(try plan(s).turnedSides.count, 0)
    s.duplex = .shortEdge
    p = try plan(s)
    equal(p.turnedSides.count, p.sides.count)
    func sum(_ p: Plan) -> Double { p.sides[1].placements[0].f + p.turnedSides[1].placements[0].f }
    check(abs(sum(p) - 841.89) < 0.001, "full-size back, got \(sum(p))")
    s.kind = .nup
    p = try plan(s)
    check(abs(sum(p) - (15 + 832.89)) < 0.001, "back with several pages, got \(sum(p))")

    // Which printer is chosen without asking
    let queues = ["Office", "Canon_G1910", "Home"]
    equal(choosePrinter(current: "", from: queues, systemDefault: "Home"), "Canon_G1910")
    equal(choosePrinter(current: "Office", from: queues, systemDefault: "Home"), "Office")
    equal(choosePrinter(current: "", from: ["Office", "Home"], systemDefault: "Home"), "Home")
    equal(choosePrinter(current: "", from: ["Office"], systemDefault: "Gone"), "")
    equal(choosePrinter(current: "", from: ["Office"], systemDefault: nil), "")
    equal(choosePrinter(current: "Gone", from: queues, systemDefault: "Home"), "")
    equal(choosePrinter(current: "", from: [], systemDefault: nil), "")
    for (text, name) in [("system default destination: Home\n", "Home"), ("시스템 기본 대상: Home\n", "Home")] {
      equal(Spooler(run: { _, _ in CommandResult(status: 0, output: text, error: "") }).defaultPrinter(), name)
    }

    // Driver detection
    let ours = "ColorModel/Color: *RGB Gray\nResolution/Print Quality: *601x600dpi 300dpi 602x600dpi 600dpi\n"
    check(Spooler(run: { _, _ in CommandResult(status: 0, output: ours, error: "") }).hasDriverOptions("x"), "our PPD")
    check(!Spooler(run: { _, _ in CommandResult(status: 0, output: "Resolution/R: *600dpi\n", error: "") })
      .hasDriverOptions("x"), "other PPD")
    // Names of files handed over by a print dialog
    equal(displayName(path: "/Users/me/보고서.pdf", title: "Untitled"), "보고서")
    equal(displayName(path: "/private/var/folders/x/T/job.pdf", title: "보고서"), "보고서")
    equal(displayName(path: "/private/tmp/job.pdf", title: " a/b:\n c "), "a b c")
    equal(displayName(path: "/tmp/job.pdf", title: " "), "job")
    equal(displayName(path: "/tmp/job.pdf", title: nil), "job")
    check(!isTemporary("/Users/me/tmp/a.pdf"), "a folder of the user named tmp")

    equal(try runCommand("env", ["printf", "ok"]).output, "ok")

    print(failures == 0 ? "core tests passed" : "\(failures) failed")
    exit(failures == 0 ? 0 : 1)
  }
}
