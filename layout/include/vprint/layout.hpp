// Page layout for printing: N-up, posters and manual duplex.
//
// Pure geometry, no PDF code. All units are PostScript points (1/72 inch) with
// the origin at the bottom-left. Sheets are always described the way the paper
// goes through the printer (portrait); landscape content is rotated onto them.
#pragma once

#include <string>
#include <vector>

namespace vprint {

constexpr double kPointsPerMm = 72.0 / 25.4;

struct Size {
  double w = 0, h = 0;
};

struct Rect {
  double x0 = 0, y0 = 0, x1 = 0, y1 = 0;
  double width() const { return x1 - x0; }
  double height() const { return y1 - y0; }
};

// PDF matrix: x' = a*x + c*y + e, y' = b*x + d*y + f
struct Matrix {
  double a = 1, b = 0, c = 0, d = 1, e = 0, f = 0;
  // The transform that applies *this first and then `next`.
  Matrix then(const Matrix& next) const;
};

struct Paper {
  Size size{595.276, 841.890};  // A4
  // Unprintable margins. Defaults are the Canon G1000/G1010 family values.
  double left = 10, right = 10, top = 9, bottom = 15;
  Rect printable() const { return {left, bottom, size.w - right, size.h - top}; }
};

struct Placement {
  int page = 0;    // 0-based source page
  Matrix matrix;   // maps the source page box (0,0)-(w,h) onto the sheet
  Rect clip;       // sheet area the page may paint
};

struct Line {
  double x0, y0, x1, y1;
};

struct Label {
  double x, y;
  bool vertical;
  std::string text;  // ASCII only
};

struct Sheet {
  std::vector<Placement> pages;
  std::vector<Line> lines;
  std::vector<Label> labels;
  bool full_size = false;  // a page at 100%, placed on the paper and not on its printable area
};

struct NupOptions {
  int per_sheet = 1;           // 1, 2, 4, 6, 8, 9 or 16
  bool columns_first = false;  // fill top to bottom before left to right
  bool border = false;
  double gap = 6;              // between cells
};

struct PosterOptions {
  int cols = 0, rows = 0;  // tile grid, or
  Size target;             // finished size; the grid is then computed
  double overlap = 10 * kPointsPerMm;
};

// One page per sheet keeps 100% scale when the page fits the paper.
std::vector<Sheet> layoutNup(const std::vector<Size>& pages, const Paper& paper,
                             const NupOptions& options);

// Tiles come out row by row, starting at the top-left of each poster.
std::vector<Sheet> layoutPoster(const std::vector<Size>& pages, const Paper& paper,
                                const PosterOptions& options);

// Which way the reader turns the paper, by physical paper edge.
enum class Binding { LongEdge, ShortEdge };

// How a printer without a duplex unit wants the second pass.
struct ManualDuplexProfile {
  bool reverse_fronts = false;
  bool reverse_backs = false;
  bool rotate_backs = false;  // for long-edge binding; short-edge is the opposite
};

struct DuplexPlan {
  // 0-based sheet-side indexes in print order; -1 is a blank side.
  std::vector<int> fronts, backs;
  bool rotate_backs = false;  // turn the back sides by 180 degrees
};

// The same sheet by 180 degrees, for backs. Sheets turn about the middle of the printable area:
// the margins are uneven, so content would end up out of reach otherwise. Full-size pages turn
// about the middle of the paper to stay in place and complete; only their border is moved in.
// Posters are single-sided and cannot be turned.
Sheet turned(const Sheet& sheet, const Paper& paper);

// Splits `sides` printed sides over physical sheets [first, last] (1-based,
// last = 0 means the end), so a jammed job can be resumed.
DuplexPlan planDuplex(int sides, Binding binding, const ManualDuplexProfile& profile,
                      int first = 1, int last = 0);

}  // namespace vprint
