// Turns the user's choices into sheets to print. No macOS frameworks here, so
// this folder is also compiled and tested on Linux.
import CVPrint
import Foundation

struct AppError: Error, Equatable {
  let message: String
  init(_ message: String) { self.message = message }
}

enum Paper: String, CaseIterable {
  case a4 = "A4", letter = "Letter"
  var size: VPSize { self == .a4 ? VPSize(w: 595.276, h: 841.890) : VPSize(w: 612, h: 792) }
}

enum LayoutKind: CaseIterable { case single, nup, poster }

enum PosterSize: String, CaseIterable {
  case grid, a3 = "A3", a2 = "A2", a1 = "A1", a0 = "A0"
  var size: VPSize {
    switch self {
    case .grid: return VPSize(w: 0, h: 0)
    case .a3: return VPSize(w: 841.890, h: 1190.551)
    case .a2: return VPSize(w: 1190.551, h: 1683.780)
    case .a1: return VPSize(w: 1683.780, h: 2383.937)
    case .a0: return VPSize(w: 2383.937, h: 3370.394)
    }
  }
}

enum Duplex: CaseIterable { case off, longEdge, shortEdge }
enum Sides: CaseIterable { case both, frontsOnly, backsOnly }

struct Settings: Equatable {
  var paper = Paper.a4
  var pages = ""  // "1-3,5"; empty means all

  var kind = LayoutKind.single
  var perSheet = 4
  var columnsFirst = false
  var border = false

  var posterSize = PosterSize.grid
  var posterColumns = 2
  var posterRows = 2
  var overlapMM = 10

  var duplex = Duplex.off
  var sides = Sides.both
  var sheets = ""  // "3-5"; empty means all

  // Posters are glued together, so they are always single-sided.
  var usesDuplex: Bool { kind != .poster && duplex != .off }
}

struct Placement {
  let page: Int  // index into Plan.pages
  let a, b, c, d, e, f: Double
  let clip: VPRect
}

struct Label {
  let x, y: Double
  let vertical: Bool
  let text: String
}

struct Sheet {
  let placements: [Placement]
  let lines: [VPRect]
  let labels: [Label]
}

struct Plan {
  var paper = Paper.a4
  var pages: [Int] = []  // 0-based pages of the document
  var sides: [Sheet] = []
  var duplex = false
  // Indexes into sides in print order; -1 is a blank side.
  var fronts: [Int] = []
  var backs: [Int] = []
  var rotateBacks = false
  var turnedSides: [Sheet] = []  // the same as sides, for backs that must be rotated
  var singleSided = false  // the printer must not print on both sides by itself

  var sheetCount: Int { max(fronts.count, backs.count) }

  // The sheets are laid out already, so CUPS must not arrange or scale them again.
  var printOptions: [String] {
    ["PageSize=" + paper.rawValue, "number-up=1", "print-scaling=none"] + (singleSided ? ["sides=one-sided"] : [])
  }

  func title(ofSide index: Int) -> String {
    duplex ? "Sheet \(index / 2 + 1), \(index % 2 == 0 ? "front" : "back")" : "Sheet \(index + 1)"
  }
}

func sheets(_ count: Int) -> String { count == 1 ? "1 sheet" : "\(count) sheets" }

private func number(_ text: Substring) -> Int? {
  let t = text.trimmingCharacters(in: .whitespaces)
  guard !t.isEmpty, t.count <= 6, t.allSatisfy({ "0123456789".contains($0) }) else { return nil }
  return Int(t)
}

// "3", "2-5" or "4-", 1-based and inclusive.
private func parseRange(_ text: Substring, count: Int, name: String) throws -> ClosedRange<Int> {
  let parts = text.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
  guard let first = number(parts[0]) else { throw AppError("\(name) must be entered like 1-3.") }
  var last = first
  if parts.count == 2 {
    if parts[1].trimmingCharacters(in: .whitespaces).isEmpty {
      last = count
    } else if let n = number(parts[1]) {
      last = n
    } else {
      throw AppError("\(name) must be entered like 1-3.")
    }
  }
  guard first <= count, last <= count else { throw AppError("\(name) only go up to \(count).") }
  guard first >= 1, first <= last else { throw AppError("\(name) must be 1 or higher, smallest first, like 1-3.") }
  return first...last
}

func parsePages(_ text: String, count: Int) throws -> [Int] {
  if text.trimmingCharacters(in: .whitespaces).isEmpty { return Array(0..<count) }
  return try text.split(separator: ",", omittingEmptySubsequences: false).flatMap { part in
    try parseRange(part, count: count, name: "Pages").map { $0 - 1 }
  }
}

private func readLayout(_ layout: OpaquePointer?) throws -> [Sheet] {
  guard let layout else { throw AppError("The layout could not be calculated.") }
  if vp_error(layout) != nil {
    throw AppError("The pages do not fit with these settings. Try fewer sheets or a smaller overlap.")
  }
  return (0..<vp_sheet_count(layout)).map { s in
    Sheet(
      placements: (0..<vp_page_count(layout, s)).map { i in
        let p = vp_page(layout, s, i)
        return Placement(page: Int(p.page), a: p.a, b: p.b, c: p.c, d: p.d, e: p.e, f: p.f, clip: p.clip)
      },
      lines: (0..<vp_line_count(layout, s)).map { vp_line(layout, s, $0) },
      labels: (0..<vp_label_count(layout, s)).map { i in
        let l = vp_label(layout, s, i)
        return Label(x: l.x, y: l.y, vertical: l.vertical, text: String(cString: l.text))
      })
  }
}

// pageSizes are the displayed sizes of every page in the document.
func makePlan(pageSizes: [VPSize], settings: Settings) throws -> Plan {
  var plan = Plan()
  plan.paper = settings.paper
  plan.singleSided = settings.usesDuplex || settings.kind == .poster
  plan.pages = try parsePages(settings.pages, count: pageSizes.count)
  guard !plan.pages.isEmpty else { throw AppError("There are no pages to print.") }
  let sizes = plan.pages.map { pageSizes[$0] }
  let count = Int32(sizes.count)
  let paper = settings.paper.size

  let layout: OpaquePointer?
  switch settings.kind {
  case .single:
    layout = vp_nup(sizes, count, paper, 1, false, settings.border)
  case .nup:
    layout = vp_nup(sizes, count, paper, Int32(settings.perSheet), settings.columnsFirst, settings.border)
  case .poster:
    layout = vp_poster(sizes, count, paper, Int32(settings.posterColumns), Int32(settings.posterRows),
      settings.posterSize.size, Double(settings.overlapMM) * 72 / 25.4)
  }
  defer { vp_free(layout) }
  plan.sides = try readLayout(layout)

  guard settings.usesDuplex else {
    plan.fronts = Array(plan.sides.indices)
    return plan
  }
  plan.duplex = true
  let total = (plan.sides.count + 1) / 2
  var range = 1...total
  if !settings.sheets.trimmingCharacters(in: .whitespaces).isEmpty {
    range = try parseRange(Substring(settings.sheets), count: total, name: "Sheets")
  }
  var fronts = [Int32](repeating: 0, count: total), backs = fronts
  let n = vp_duplex(Int32(plan.sides.count), settings.duplex == .shortEdge,
    Int32(range.lowerBound), Int32(range.upperBound), &fronts, &backs, &plan.rotateBacks)
  guard n > 0 else { throw AppError("The range of sheets is not valid.") }
  if plan.rotateBacks {
    let turned = vp_turned(layout, paper)
    defer { vp_free(turned) }
    plan.turnedSides = try readLayout(turned)
  }
  if settings.sides != .backsOnly { plan.fronts = fronts.prefix(Int(n)).map(Int.init) }
  if settings.sides != .frontsOnly { plan.backs = backs.prefix(Int(n)).map(Int.init) }
  // A single odd side needs no second pass.
  if settings.sides == .both && plan.backs.allSatisfy({ $0 < 0 }) { plan.backs = [] }
  return plan
}
