// Draws laid-out sheets with PDFKit, both on screen and into the PDF to print.
import AppKit
import CVPrint
import CoreText
import PDFKit

final class PDFSource: @unchecked Sendable {
  let data: Data
  private let document: PDFDocument
  let pageSizes: [VPSize]
  let title: String?

  init(data: Data) throws {
    guard let document = PDFDocument(data: data) else { throw AppError("This PDF could not be read.") }
    guard !document.isLocked else { throw AppError("Password-protected PDFs can’t be opened.") }
    guard document.allowsPrinting else { throw AppError("This PDF does not allow printing.") }
    self.data = data
    self.document = document
    title = document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String
    pageSizes = (0..<document.pageCount).map { index in
      guard let page = document.page(at: index) else { return VPSize(w: 0, h: 0) }
      let box = page.bounds(for: .cropBox)
      return page.rotation % 180 == 0
        ? VPSize(w: Double(box.width), h: Double(box.height))
        : VPSize(w: Double(box.height), h: Double(box.width))
    }
  }

  func draw(_ sheet: Sheet, of plan: Plan, in context: CGContext) {
    for p in sheet.placements {
      guard let page = document.page(at: plan.pages[p.page]) else { continue }
      context.saveGState()
      context.clip(to: CGRect(x: p.clip.x0, y: p.clip.y0, width: p.clip.x1 - p.clip.x0, height: p.clip.y1 - p.clip.y0))
      context.concatenate(CGAffineTransform(a: CGFloat(p.a), b: CGFloat(p.b), c: CGFloat(p.c),
        d: CGFloat(p.d), tx: CGFloat(p.e), ty: CGFloat(p.f)))
      // Includes annotations and form fields, and applies the page's own rotation.
      page.draw(with: .cropBox, to: context)
      context.restoreGState()
    }

    context.saveGState()
    context.setStrokeColor(CGColor(gray: 0.5, alpha: 1))
    context.setLineWidth(0.4)
    for l in sheet.lines {
      context.move(to: CGPoint(x: l.x0, y: l.y0))
      context.addLine(to: CGPoint(x: l.x1, y: l.y1))
      context.strokePath()
    }
    context.restoreGState()
    for label in sheet.labels { draw(label, in: context) }
  }

  private func draw(_ label: Label, in context: CGContext) {
    let attributes: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 7), .foregroundColor: NSColor(white: 0.3, alpha: 1),
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: label.text, attributes: attributes) as CFAttributedString)
    let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    context.saveGState()
    context.translateBy(x: CGFloat(label.x), y: CGFloat(label.y))
    if label.vertical { context.rotate(by: .pi / 2) }
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: -2, y: -2, width: width + 4, height: 10))
    context.textMatrix = .identity
    context.textPosition = .zero
    CTLineDraw(line, context)
    context.restoreGState()
  }

  // Like write, but replaces an existing file only once the new one is complete.
  func save(_ plan: Plan, order: [Int], rotate: Bool, to file: URL) throws {
    let files = FileManager.default
    // On the same volume as the file, so a full disk is noticed here.
    let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: file.deletingLastPathComponent(), create: true)
    defer { try? files.removeItem(at: folder) }
    let new = folder.appendingPathComponent(file.lastPathComponent)
    try write(plan, order: order, rotate: rotate, to: new)
    if files.fileExists(atPath: file.path) {
      _ = try files.replaceItemAt(file, withItemAt: new)  // keeps the old file's permissions
    } else {
      try files.moveItem(at: new, to: file)
    }
  }

  // Writes plan.sides[order[i]] as page i; -1 writes a blank page.
  func write(_ plan: Plan, order: [Int], rotate: Bool, to file: URL) throws {
    let size = plan.paper.size
    var box = CGRect(x: 0, y: 0, width: size.w, height: size.h)
    guard let context = CGContext(file as CFURL, mediaBox: &box, nil) else {
      throw AppError("The PDF could not be saved: \(file.lastPathComponent)")
    }
    for index in order {
      context.beginPDFPage(nil)
      if index >= 0 {
        context.saveGState()
        if rotate {
          let turn = vp_half_turn(size)
          context.translateBy(x: turn.w, y: turn.h)
          context.rotate(by: .pi)
        }
        draw(plan.sides[index], of: plan, in: context)
        context.restoreGState()
      }
      context.endPDFPage()
    }
    context.closePDF()
    // Core Graphics reports write errors only by leaving a broken file behind.
    guard PDFDocument(url: file)?.pageCount == order.count else {
      throw AppError("The PDF could not be saved: \(file.lastPathComponent)")
    }
  }
}
