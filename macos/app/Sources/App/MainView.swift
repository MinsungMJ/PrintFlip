import AppKit
import SwiftUI

struct MainView: View {
  @ObservedObject var model: AppModel

  var body: some View {
    HStack(spacing: 0) {
      VStack(spacing: 0) {
        ScrollView { SettingsView(model: model).padding(16) }
        Divider()
        ActionBar(model: model).padding(16)
      }
      .frame(width: 300)
      Divider()
      PreviewPane(model: model)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .underPageBackgroundColor))
    }
    .frame(minWidth: 820, minHeight: 600)
    .dropDestination(for: URL.self) { urls, _ in
      guard let url = urls.first(where: { $0.pathExtension.lowercased() == "pdf" }) else { return false }
      model.open(url)
      return true
    }
    .sheet(isPresented: Binding(get: { model.isPrinting }, set: { _ in })) {
      PrintingView(model: model).interactiveDismissDisabled()
    }
  }
}

private struct SettingsView: View {
  @ObservedObject var model: AppModel

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Section("Document") {
        HStack {
          Text(model.source == nil ? "No file selected" : model.documentName).lineLimit(1).truncationMode(.middle)
          Spacer()
          Button("Open…") { model.chooseFile() }
        }
        Row("Pages") {
          TextField("All (e.g. 1-3,5)", text: $model.settings.pages)
        }
      }

      Section("Layout") {
        Picker("Layout", selection: $model.settings.kind) {
          Text("Single").tag(LayoutKind.single)
          Text("Multi-page").tag(LayoutKind.nup)
          Text("Poster").tag(LayoutKind.poster)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        switch model.settings.kind {
        case .single: Toggle("Border", isOn: $model.settings.border)
        case .nup: nupSettings
        case .poster: posterSettings
        }
      }

      if model.settings.kind != .poster {
        Section("Double-sided (manual)") {
          Picker("Double-sided", selection: $model.settings.duplex) {
            Text("Off").tag(Duplex.off)
            Text("Flip on long edge").tag(Duplex.longEdge)
            Text("Flip on short edge").tag(Duplex.shortEdge)
          }
          .labelsHidden()
          if model.settings.usesDuplex { duplexSettings }
        }
      }

      Section("Printer") {
        HStack {
          Picker("Printer", selection: $model.printer) {
            if model.printer.isEmpty { Text(model.printers.isEmpty ? "No printers" : "Choose a printer").tag("") }
            ForEach(model.printers, id: \.self) { name in
              Text(name.replacingOccurrences(of: "_", with: " ")).tag(name)
            }
          }
          .labelsHidden()
          Button { model.loadPrinters() } label: { Image(systemName: "arrow.clockwise") }
            .help("Refresh the printer list")
        }
        Row("Paper") {
          Picker("Paper", selection: $model.settings.paper) {
            ForEach(Paper.allCases, id: \.self) { Text($0.rawValue).tag($0) }
          }
          .labelsHidden()
        }
        if model.hasDriverOptions {
          Row("Color") {
            Picker("Color", selection: $model.color) {
              Text("Color").tag(ColorChoice.color)
              Text("Black & White").tag(ColorChoice.gray)
            }
            .labelsHidden()
          }
          Row("Quality") {
            Picker("Quality", selection: $model.quality) {
              Text("Automatic").tag(Quality.automatic)
              Text("Draft").tag(Quality.draft)
              Text("High").tag(Quality.high)
            }
            .labelsHidden()
          }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder private var nupSettings: some View {
    Row("Per sheet") {
      Picker("Per sheet", selection: $model.settings.perSheet) {
        ForEach([2, 4, 6, 8, 9, 16], id: \.self) { Text("\($0) pages").tag($0) }
      }
      .labelsHidden()
    }
    Row("Order") {
      Picker("Order", selection: $model.settings.columnsFirst) {
        Text("Across, then down").tag(false)
        Text("Down, then across").tag(true)
      }
      .labelsHidden()
    }
    Toggle("Border", isOn: $model.settings.border)
  }

  @ViewBuilder private var posterSettings: some View {
    Row("Size") {
      Picker("Size", selection: $model.settings.posterSize) {
        Text("By number of sheets").tag(PosterSize.grid)
        ForEach([PosterSize.a3, .a2, .a1, .a0], id: \.self) { Text($0.rawValue).tag($0) }
      }
      .labelsHidden()
    }
    if model.settings.posterSize == .grid {
      Stepper("Columns: \(model.settings.posterColumns)", value: $model.settings.posterColumns, in: 1...10)
      Stepper("Rows: \(model.settings.posterRows)", value: $model.settings.posterRows, in: 1...10)
    }
    Stepper("Overlap: \(model.settings.overlapMM) mm", value: $model.settings.overlapMM, in: 0...30, step: 5)
    Hint("From column 2 and row 2 on, cut along the gray lines at the left and top, then glue the sheet over its neighbor.")
  }

  @ViewBuilder private var duplexSettings: some View {
    Row("Sides") {
      Picker("Sides", selection: $model.settings.sides) {
        Text("Fronts and backs").tag(Sides.both)
        Text("Fronts only").tag(Sides.frontsOnly)
        Text("Backs only").tag(Sides.backsOnly)
      }
      .labelsHidden()
    }
    Row("Sheets") {
      TextField("All (e.g. 3-5)", text: $model.settings.sheets)
    }
    Hint("After a paper jam, choose only the sides and sheets to print again.")
  }
}

private struct ActionBar: View {
  @ObservedObject var model: AppModel

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let problem = model.problem {
        Text(problem).foregroundColor(.red).font(.callout)
      } else if let plan = model.plan {
        Text(sheets(plan.sheetCount) + (plan.duplex ? ", double-sided" : "")).font(.callout)
      }
      HStack {
        Button("Save as PDF…") { model.savePDF() }.disabled(model.plan == nil)
        Spacer()
        Button("Print") { model.startPrinting() }
          .buttonStyle(.borderedProminent)
          .disabled(!model.canPrint)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

private struct PreviewPane: View {
  @ObservedObject var model: AppModel

  var body: some View {
    if let source = model.source, let plan = model.plan, plan.sides.indices.contains(model.preview) {
      VStack(spacing: 12) {
        SheetPreview(source: source, plan: plan, side: model.preview)
          .aspectRatio(CGFloat(plan.paper.size.w / plan.paper.size.h), contentMode: .fit)
          .shadow(radius: 4)
        HStack(spacing: 16) {
          Button { model.preview -= 1 } label: { Image(systemName: "chevron.left") }
            .disabled(model.preview == 0)
            .keyboardShortcut(.leftArrow, modifiers: .command)
            .help("Previous")
          Text("\(plan.title(ofSide: model.preview)) (\(model.preview + 1)/\(plan.sides.count))")
            .monospacedDigit()
          Button { model.preview += 1 } label: { Image(systemName: "chevron.right") }
            .disabled(model.preview == plan.sides.count - 1)
            .keyboardShortcut(.rightArrow, modifiers: .command)
            .help("Next")
        }
      }
      .padding(24)
    } else if model.source == nil {
      VStack(spacing: 12) {
        Image(systemName: "doc.richtext").font(.system(size: 48)).foregroundColor(.secondary)
        Text("Drop a PDF here").font(.title3)
        Button("Open File…") { model.chooseFile() }
      }
    } else {
      Text("Check the settings").foregroundColor(.secondary)
    }
  }
}

private struct SheetPreview: NSViewRepresentable {
  let source: PDFSource
  let plan: Plan
  let side: Int

  func makeNSView(context: Context) -> SheetNSView { SheetNSView() }

  func updateNSView(_ view: SheetNSView, context: Context) {
    view.content = (source, plan, side)
    view.needsDisplay = true
  }
}

final class SheetNSView: NSView {
  var content: (source: PDFSource, plan: Plan, side: Int)?

  override func draw(_ dirtyRect: NSRect) {
    guard let content, let context = NSGraphicsContext.current?.cgContext else { return }
    let size = content.plan.paper.size
    context.saveGState()
    context.clip(to: bounds)
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(bounds)
    context.scaleBy(x: bounds.width / CGFloat(size.w), y: bounds.height / CGFloat(size.h))
    content.source.draw(content.plan.sides[content.side], of: content.plan, in: context)
    context.restoreGState()
  }
}

// MARK: Small building blocks

private struct Section<Content: View>: View {
  let title: String
  let content: Content

  init(_ title: String, @ViewBuilder content: () -> Content) {
    self.title = title
    self.content = content()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.headline)
      content
    }
  }
}

private struct Row<Content: View>: View {
  let title: String
  let content: Content

  init(_ title: String, @ViewBuilder content: () -> Content) {
    self.title = title
    self.content = content()
  }

  var body: some View {
    HStack {
      Text(title).frame(width: 72, alignment: .leading)
      content
    }
  }
}

private struct Hint: View {
  let text: String
  init(_ text: String) { self.text = text }
  var body: some View {
    Text(text).font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
  }
}
