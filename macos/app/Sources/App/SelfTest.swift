// Checks PDF drawing on the Mac that builds the app: rotation, crop boxes,
// annotations, N-up, posters and rotated backs. Run with --self-test.
import AppKit
import CVPrint
import PDFKit

@MainActor
func selfTest() -> Bool {
  var ok = true
  func check(_ condition: Bool, _ what: String) {
    if !condition {
      ok = false
      print("FAIL: \(what)")
    }
  }

  let folder = FileManager.default.temporaryDirectory.appendingPathComponent("printflip-test-" + UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  do {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

    // A page whose visible part is 400 x 600 at (100, 50): red bottom left,
    // green top right, and a black square annotation bottom right.
    let plain = folder.appendingPathComponent("plain.pdf")
    var media = CGRect(x: 0, y: 0, width: 600, height: 800)
    guard let context = CGContext(plain as CFURL, mediaBox: &media, nil) else { throw AppError("no PDF context") }
    for _ in 0..<2 {
      context.beginPDFPage(nil)
      context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
      context.fill(CGRect(x: 0, y: 0, width: 200, height: 150))  // also outside the crop box
      context.setFillColor(CGColor(red: 0, green: 1, blue: 0, alpha: 1))
      context.fill(CGRect(x: 400, y: 550, width: 100, height: 100))
      context.endPDFPage()
    }
    context.closePDF()
    guard let document = PDFDocument(url: plain), let first = document.page(at: 0), let second = document.page(at: 1)
    else { throw AppError("cannot reopen the test PDF") }
    for page in [first, second] { page.setBounds(CGRect(x: 100, y: 50, width: 400, height: 600), for: .cropBox) }
    let square = PDFAnnotation(bounds: CGRect(x: 420, y: 60, width: 60, height: 60), forType: .square, withProperties: nil)
    square.color = .black
    square.interiorColor = .black
    first.addAnnotation(square)
    second.rotation = 90
    guard let data = document.dataRepresentation() else { throw AppError("cannot write the test PDF") }
    let source = try PDFSource(data: data)

    check(source.pageSizes.count == 2, "page count")
    check(abs(source.pageSizes[0].w - 400) < 1 && abs(source.pageSizes[0].h - 600) < 1, "crop box size")
    check(abs(source.pageSizes[1].w - 600) < 1 && abs(source.pageSizes[1].h - 400) < 1, "rotated size")

    func output(_ settings: Settings, backs: Bool = false) throws -> Bitmap {
      let plan = try makePlan(pageSizes: source.pageSizes, settings: settings)
      let file = folder.appendingPathComponent(UUID().uuidString + ".pdf")
      try source.write(plan, order: backs ? plan.backs : plan.fronts, rotate: backs && plan.rotateBacks, to: file)
      return try Bitmap(file)
    }

    // Unscaled and centred on A4: the visible part starts at (97.6, 120.9).
    var settings = Settings()
    let single = try output(settings)
    check(single.pages == 2, "one sheet per page")
    check(single.color(0, 110, 130) == "red", "bottom left is red, got \(single.color(0, 110, 130))")
    check(single.color(0, 480, 700) == "green", "top right is green, got \(single.color(0, 480, 700))")
    check(single.color(0, 447, 160) == "black", "annotation is printed, got \(single.color(0, 447, 160))")
    check(single.color(0, 90, 130) == "white", "content outside the crop box is hidden")
    check(single.color(0, 298, 420) == "white", "middle is empty")

    // Page 2 shows turned clockwise: red top left. On a portrait sheet it is
    // turned back counter-clockwise, so red ends up bottom left again.
    check(single.color(1, 110, 130) == "red", "rotated page, got \(single.color(1, 110, 130))")
    check(single.color(1, 480, 700) == "green", "rotated page, top right, got \(single.color(1, 480, 700))")

    // Both pages on a sheet, and a poster of page 1.
    settings.kind = .nup
    settings.perSheet = 2
    check(try output(settings).pages == 1, "two pages on one sheet")
    settings = Settings()
    settings.kind = .poster
    settings.pages = "1"
    let poster = try output(settings)
    check(poster.pages == 4, "poster has four tiles")
    check(poster.color(2, 60, 60) == "red", "third tile is bottom left, got \(poster.color(2, 60, 60))")
    check(poster.color(1, 540, 780) == "green", "second tile is top right, got \(poster.color(1, 540, 780))")

    // Backs: upright for the long edge, turned for the short edge.
    settings = Settings()
    settings.pages = "2,1"
    settings.duplex = .longEdge
    check(try output(settings, backs: true).color(0, 110, 130) == "red", "long-edge back is upright")
    settings.duplex = .shortEdge
    let turned = try output(settings, backs: true)
    check(turned.color(0, 485, 712) == "red", "short-edge back is turned")
    // Page 1's red area starts 120.9 pt from the edge, and a full-size page keeps its place.
    check(turned.color(0, 485, 718) == "red" && turned.color(0, 485, 724) == "white", "short-edge back keeps its place")

    // Saving over a file: it survives a failed write, and keeps its permissions.
    let saved = folder.appendingPathComponent("saved.pdf")
    try Data("old".utf8).write(to: saved)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: saved.path)
    let plan = try makePlan(pageSizes: source.pageSizes, settings: Settings())
    var limit = rlimit()
    getrlimit(RLIMIT_FSIZE, &limit)
    let normal = limit
    limit.rlim_cur = 512
    signal(SIGXFSZ, SIG_IGN)
    setrlimit(RLIMIT_FSIZE, &limit)
    let failed = (try? source.save(plan, [(plan.fronts, false, saved)])) == nil
    limit = normal
    setrlimit(RLIMIT_FSIZE, &limit)
    check(failed, "a failed write is reported")
    check((try? Data(contentsOf: saved)) == Data("old".utf8), "a failed write keeps the old file")
    // The second of the two can't be saved, so the first may not change either.
    let blocked = folder.appendingPathComponent("blocked.pdf")
    try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: false)
    check((try? source.save(plan, [(plan.fronts, false, saved), (plan.fronts, false, blocked)])) == nil, "a failed pair is reported")
    let link = folder.appendingPathComponent("link.pdf")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: saved)
    check((try? source.save(plan, [(plan.fronts, false, saved), (plan.fronts, false, link)])) == nil, "one file for both sides is refused")
    check((try? Data(contentsOf: saved)) == Data("old".utf8), "a failed pair keeps the old files")
    try source.save(plan, [(plan.fronts, false, link)])
    check((try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) != nil, "links are kept")
    check(PDFDocument(url: saved)?.pageCount == 2, "the file is replaced")
    let mode = try FileManager.default.attributesOfItem(atPath: saved.path)[.posixPermissions] as? Int
    check(mode == 0o600, "permissions are kept, got \(String(mode ?? 0, radix: 8))")
  } catch {
    check(false, (error as? AppError)?.message ?? "\(error)")
  }
  print(ok ? "self-test passed" : "self-test failed")
  return ok
}

// Pages rendered at one pixel per point with Core Graphics, not PDFKit.
private struct Bitmap {
  private let width = 595, height = 842
  private var pixels: [[UInt8]] = []
  var pages: Int { pixels.count }

  init(_ file: URL) throws {
    guard let document = CGPDFDocument(file as CFURL) else { throw AppError("cannot read the output PDF") }
    for index in 0..<document.numberOfPages {
      guard let page = document.page(at: index + 1),
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { throw AppError("cannot render the output PDF") }
      context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
      context.fill(CGRect(x: 0, y: 0, width: width, height: height))
      context.drawPDFPage(page)
      guard let memory = context.data else { throw AppError("cannot read pixels") }
      pixels.append(Array(UnsafeRawBufferPointer(start: memory, count: width * height * 4)))
    }
  }

  // Points from the bottom left; rows are stored from the top.
  func color(_ page: Int, _ x: Int, _ y: Int) -> String {
    guard pixels.indices.contains(page) else { return "no page" }
    let at = ((height - 1 - y) * width + x) * 4
    let rgb = pixels[page][at..<at + 3].map { Int($0) }
    // Color matching shifts values, so compare loosely.
    switch (rgb[0] > 150, rgb[1] > 150, rgb[2] > 150) {
    case (true, true, true): return "white"
    case (false, false, false): return "black"
    case (true, false, false): return "red"
    case (false, true, false): return "green"
    default: return "\(rgb)"
    }
  }
}
