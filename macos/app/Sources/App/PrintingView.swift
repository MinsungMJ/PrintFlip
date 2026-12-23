// The dialog shown while printing, including the reload guide for manual duplex.
import SwiftUI

struct PrintingView: View {
  @ObservedObject var model: AppModel

  var body: some View {
    VStack(spacing: 20) {
      switch model.stage {
      case .sending(let side): sending(side)
      case .reload: reload
      case .finished:
        message("checkmark.circle", .green, "Everything was sent to the printer",
          model.plan?.duplex == true
            ? "If a back jammed or came out wrong, close this, set “Sides” and “Sheets”, and print again."
            : "The last sheet may take a moment to come out.")
      case .cancelled: message("xmark.circle", .secondary, "Printing was canceled", "Pages the printer has already received may still come out.")
      case .failed(let reason): message("exclamationmark.triangle", .orange, "Printing failed", reason)
      case nil: EmptyView()
      }
    }
    .padding(28)
    .frame(width: 620)
  }

  private func sending(_ side: PrintJob.Side) -> some View {
    VStack(spacing: 14) {
      ProgressView()
      Text(side == .fronts ? "Printing the fronts" : side == .backs ? "Printing the backs" : "Printing")
        .font(.title3)
      Text("If this takes long, check the printer’s power, paper and cable.").foregroundColor(.secondary)
      Button("Cancel") { model.cancelPrinting() }
    }
  }

  private var reload: some View {
    VStack(spacing: 18) {
      Text("Turn the paper over and reload it").font(.title2)
      Text("Wait until all fronts have come out (\(sheets(model.plan?.fronts.count ?? 0))), then start.")
        .foregroundColor(.secondary)
      HStack(alignment: .top, spacing: 16) {
        step(1, "Take all unused paper out of the rear tray.") { TrayPicture(paper: .blank) }
        step(2, "Pick up the printed sheets in the order they lie. Hold them with the blank side facing you.") { SheetPicture() }
        step(3, "Insert them with the edge that came out first at the bottom.") { TrayPicture(paper: .printed) }
      }
      HStack {
        Button("Stop") { model.cancelPrinting() }
        Spacer()
        Button("Continue with Backs") { model.continueWithBacks() }
          .buttonStyle(.borderedProminent)
      }
    }
  }

  private func step<Picture: View>(_ number: Int, _ text: String, @ViewBuilder picture: () -> Picture) -> some View {
    VStack(spacing: 8) {
      picture().frame(width: 150, height: 150)
      Text("\(number). \(text)").font(.callout).multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity)
  }

  private func message(_ symbol: String, _ color: Color, _ title: String, _ text: String) -> some View {
    VStack(spacing: 14) {
      Image(systemName: symbol).font(.system(size: 40)).foregroundColor(color)
      Text(title).font(.title3)
      Text(text).foregroundColor(.secondary).multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
      Button("Close") { model.closePrinting() }.keyboardShortcut(.defaultAction)
    }
  }
}

// A sheet seen from its blank side. The bar marks the edge that came out first.
private struct PaperShape: View {
  var body: some View {
    ZStack(alignment: .bottom) {
      Rectangle().fill(Color.white)
      Rectangle().fill(Color.accentColor).frame(height: 7)
      Rectangle().stroke(Color.gray, lineWidth: 1)
    }
  }
}

private struct SheetPicture: View {
  var body: some View {
    VStack(spacing: 6) {
      ZStack {
        PaperShape()
        Text("Blank side").font(.caption).foregroundColor(.gray)
      }
      .frame(width: 74, height: 104)
      Text("Blue edge: came out first").font(.caption).foregroundColor(.accentColor)
    }
  }
}

private struct TrayPicture: View {
  enum Paper { case blank, printed }
  let paper: Paper

  var body: some View {
    VStack(spacing: 2) {
      Image(systemName: paper == .blank ? "arrow.up" : "arrow.down").font(.title2).foregroundColor(.accentColor)
      if paper == .blank {
        Rectangle().fill(Color.white).overlay(Rectangle().stroke(Color.gray, lineWidth: 1))
          .frame(width: 60, height: 54)
      } else {
        PaperShape().frame(width: 60, height: 54)
      }
      // The printer, seen from the front with its tray at the back.
      RoundedRectangle(cornerRadius: 6).fill(Color.gray).frame(width: 124, height: 40)
        .overlay(RoundedRectangle(cornerRadius: 2).fill(Color.black.opacity(0.6)).frame(width: 84, height: 6))
    }
  }
}
