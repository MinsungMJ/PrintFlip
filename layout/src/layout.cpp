#include "vprint/layout.hpp"

#include <algorithm>
#include <cmath>
#include <stdexcept>

namespace vprint {
namespace {

constexpr double kFitTolerance = 1.0;  // e.g. 595 vs 595.276 for A4
constexpr double kBorderInset = 1.0;   // drivers round the paper size, which can cut a line on the very edge

void checkInput(const std::vector<Size>& pages, const Paper& paper) {
  const Rect area = paper.printable();
  if (area.width() <= 0 || area.height() <= 0)
    throw std::invalid_argument("paper margins leave no printable area");
  for (const Size& page : pages)
    if (!(page.w > 0) || !(page.h > 0)) throw std::invalid_argument("page has an empty size");
}

double fitScale(Size page, double w, double h) { return std::min(w / page.w, h / page.h); }

Size rotated(Size s) { return {s.h, s.w}; }

// Centres a page in `cell`, optionally turned 90 degrees counter-clockwise.
Matrix centred(Size page, const Rect& cell, double scale, bool rotate) {
  const Size box = rotate ? rotated(page) : page;
  const double x = cell.x0 + (cell.width() - scale * box.w) / 2;
  const double y = cell.y0 + (cell.height() - scale * box.h) / 2;
  if (rotate) return {0, scale, -scale, 0, x + scale * page.h, y};
  return {scale, 0, 0, scale, x, y};
}

Rect apply(const Matrix& m, const Rect& r) {
  const double xa = m.a * r.x0 + m.c * r.y0 + m.e, ya = m.b * r.x0 + m.d * r.y0 + m.f;
  const double xb = m.a * r.x1 + m.c * r.y1 + m.e, yb = m.b * r.x1 + m.d * r.y1 + m.f;
  return {std::min(xa, xb), std::min(ya, yb), std::max(xa, xb), std::max(ya, yb)};
}

// Draws a border around `box`, moved inwards where the printer could not print it.
void addBorder(Sheet& sheet, const Rect& box, const Rect& printable) {
  const Rect r{std::max(box.x0, printable.x0 + kBorderInset), std::max(box.y0, printable.y0 + kBorderInset),
               std::min(box.x1, printable.x1 - kBorderInset), std::min(box.y1, printable.y1 - kBorderInset)};
  sheet.lines.push_back({r.x0, r.y0, r.x1, r.y0});
  sheet.lines.push_back({r.x1, r.y0, r.x1, r.y1});
  sheet.lines.push_back({r.x1, r.y1, r.x0, r.y1});
  sheet.lines.push_back({r.x0, r.y1, r.x0, r.y0});
}

std::vector<Sheet> layoutSingle(const std::vector<Size>& pages, const Paper& paper, bool border) {
  const Rect full{0, 0, paper.size.w, paper.size.h};
  const Rect area = paper.printable();
  std::vector<Sheet> sheets;
  for (size_t i = 0; i < pages.size(); ++i) {
    const Size page = pages[i];
    const bool rotate =
        fitScale(rotated(page), full.width(), full.height()) > fitScale(page, full.width(), full.height());
    const Size box = rotate ? rotated(page) : page;
    const bool fits = box.w <= full.width() + kFitTolerance && box.h <= full.height() + kFitTolerance;
    const Matrix m = fits ? centred(page, full, 1.0, rotate)
                          : centred(page, area, fitScale(box, area.width(), area.height()), rotate);
    Sheet sheet;
    sheet.pages.push_back({static_cast<int>(i), m, full});
    sheet.full_size = fits;
    if (border) addBorder(sheet, apply(m, {0, 0, page.w, page.h}), area);
    sheets.push_back(std::move(sheet));
  }
  return sheets;
}

}  // namespace

Matrix Matrix::then(const Matrix& n) const {
  return {a * n.a + b * n.c,       a * n.b + b * n.d,       c * n.a + d * n.c,
          c * n.b + d * n.d,       e * n.a + f * n.c + n.e, e * n.b + f * n.d + n.f};
}

std::vector<Sheet> layoutNup(const std::vector<Size>& pages, const Paper& paper,
                             const NupOptions& options) {
  checkInput(pages, paper);
  const int n = options.per_sheet;
  static const int kAllowed[] = {1, 2, 4, 6, 8, 9, 16};
  if (std::find(std::begin(kAllowed), std::end(kAllowed), n) == std::end(kAllowed))
    throw std::invalid_argument("pages per sheet must be 1, 2, 4, 6, 8, 9 or 16");
  if (n == 1) return layoutSingle(pages, paper, options.border);
  if (pages.empty()) return {};

  // Work in the reader's view of the sheet, which may be landscape.
  const Rect area = paper.printable();
  const Rect landscape{area.y0, paper.size.w - area.x1, area.y1, paper.size.w - area.x0};
  const Matrix to_paper_landscape{0, 1, -1, 0, paper.size.w, 0};

  // Choose the grid and orientation that keep the first page largest.
  int cols = 1, rows = n;
  bool turn = false;
  double best = -1;
  for (int c = 1; c <= n; ++c) {
    if (n % c) continue;
    const int r = n / c;
    for (bool t : {false, true}) {
      const Rect& view = t ? landscape : area;
      const double w = (view.width() - (c - 1) * options.gap) / c;
      const double h = (view.height() - (r - 1) * options.gap) / r;
      if (w <= 0 || h <= 0) continue;
      const double scale = fitScale(pages[0], w, h);
      if (scale > best * (1 + 1e-9)) best = scale, cols = c, rows = r, turn = t;
    }
  }
  if (best <= 0) throw std::invalid_argument("paper is too small for this many pages per sheet");

  const Rect& view = turn ? landscape : area;
  const Matrix to_paper = turn ? to_paper_landscape : Matrix{};
  const double cw = (view.width() - (cols - 1) * options.gap) / cols;
  const double ch = (view.height() - (rows - 1) * options.gap) / rows;

  std::vector<Sheet> sheets((pages.size() + n - 1) / n);
  for (size_t i = 0; i < pages.size(); ++i) {
    const int slot = static_cast<int>(i % n);
    const int col = options.columns_first ? slot / rows : slot % cols;
    const int row = options.columns_first ? slot % rows : slot / cols;
    const double x = view.x0 + col * (cw + options.gap);
    const double top = view.y1 - row * (ch + options.gap);
    const Rect cell{x, top - ch, x + cw, top};
    const Matrix m = centred(pages[i], cell, fitScale(pages[i], cw, ch), false).then(to_paper);
    const Rect box = apply(m, {0, 0, pages[i].w, pages[i].h});
    Sheet& sheet = sheets[i / n];
    sheet.pages.push_back({static_cast<int>(i), m, box});
    if (options.border) addBorder(sheet, box, area);
  }
  return sheets;
}

std::vector<Sheet> layoutPoster(const std::vector<Size>& pages, const Paper& paper,
                                const PosterOptions& options) {
  checkInput(pages, paper);
  const Rect area = paper.printable();
  const double w = area.width(), h = area.height(), ov = options.overlap;
  if (ov < 0 || ov >= std::min(w, h) / 2) throw std::invalid_argument("poster overlap is out of range");
  const bool by_size = options.target.w > 0 && options.target.h > 0;
  if (!by_size && (options.cols < 1 || options.rows < 1))
    throw std::invalid_argument("poster needs a grid or a finished size");

  std::vector<Sheet> sheets;
  for (size_t i = 0; i < pages.size(); ++i) {
    const Size page = pages[i];
    int cols = options.cols, rows = options.rows;
    bool rotate;
    double scale;
    if (by_size) {
      scale = std::max(fitScale(page, options.target.w, options.target.h),
                       fitScale(rotated(page), options.target.w, options.target.h));
      auto tiles = [&](double length, double tile) {
        return std::max(1, static_cast<int>(std::ceil((length - ov) / (tile - ov) - 1e-6)));
      };
      const Size s{page.w * scale, page.h * scale};
      const int c0 = tiles(s.w, w), r0 = tiles(s.h, h), c1 = tiles(s.h, w), r1 = tiles(s.w, h);
      rotate = c1 * r1 < c0 * r0;
      cols = rotate ? c1 : c0;
      rows = rotate ? r1 : r0;
    }
    if (static_cast<long>(cols) * rows > 400) throw std::invalid_argument("poster needs too many sheets");
    const Rect whole{0, 0, cols * w - (cols - 1) * ov, rows * h - (rows - 1) * ov};
    if (!by_size) {
      const double upright = fitScale(page, whole.width(), whole.height());
      const double turned = fitScale(rotated(page), whole.width(), whole.height());
      rotate = turned > upright * (1 + 1e-9);
      scale = std::max(upright, turned);
    }
    const Matrix on_poster = centred(page, whole, scale, rotate);

    for (int r = 0; r < rows; ++r) {
      for (int c = 0; c < cols; ++c) {
        const double x = c * (w - ov);
        const double y = whole.y1 - r * (h - ov) - h;
        Sheet sheet;
        sheet.pages.push_back({static_cast<int>(i),
                               on_poster.then({1, 0, 0, 1, area.x0 - x, area.y0 - y}), area});
        // Trim along these edges, then glue over the neighbour's overlap strip.
        if (c > 0) sheet.lines.push_back({area.x0, area.y0, area.x0, area.y1});
        if (r > 0) sheet.lines.push_back({area.x0, area.y1, area.x1, area.y1});
        // The label sits in a strip that the next tile covers.
        const std::string name = "page " + std::to_string(i + 1) + "  row " + std::to_string(r + 1) +
                                 "  col " + std::to_string(c + 1);
        if (ov >= 14) {
          if (r + 1 < rows)
            sheet.labels.push_back({area.x0 + ov + 4, area.y0 + 4, false, name});
          else if (c + 1 < cols)
            sheet.labels.push_back({area.x1 - 4, area.y0 + 4, true, name});
        }
        sheets.push_back(std::move(sheet));
      }
    }
  }
  return sheets;
}

Sheet turned(const Sheet& sheet, const Paper& paper) {
  if (!sheet.labels.empty()) throw std::invalid_argument("posters cannot be turned");
  const Rect area = paper.printable();
  const Matrix turn = sheet.full_size
                          ? Matrix{-1, 0, 0, -1, paper.size.w, paper.size.h}
                          : Matrix{-1, 0, 0, -1, area.x0 + area.x1, area.y0 + area.y1};
  Sheet result = sheet;
  for (Placement& p : result.pages) {
    p.matrix = p.matrix.then(turn);
    p.clip = apply(turn, p.clip);
  }
  for (Line& l : result.lines) {
    const auto x = [&](double v) {
      return std::clamp(turn.e - v, area.x0 + kBorderInset, area.x1 - kBorderInset);
    };
    const auto y = [&](double v) {
      return std::clamp(turn.f - v, area.y0 + kBorderInset, area.y1 - kBorderInset);
    };
    l = {x(l.x0), y(l.y0), x(l.x1), y(l.y1)};
  }
  return result;
}

DuplexPlan planDuplex(int sides, Binding binding, const ManualDuplexProfile& profile, int first,
                      int last) {
  const int total = (sides + 1) / 2;
  if (last == 0) last = total;
  if (sides < 0 || (total > 0 && (first < 1 || last > total || first > last)))
    throw std::invalid_argument("sheet range is outside the document");
  DuplexPlan plan;
  for (int s = first; s <= last; ++s) {
    plan.fronts.push_back(2 * (s - 1));
    // Odd documents still feed the last sheet so the stack stays together.
    plan.backs.push_back(2 * s - 1 < sides ? 2 * s - 1 : -1);
  }
  if (profile.reverse_fronts) std::reverse(plan.fronts.begin(), plan.fronts.end());
  if (profile.reverse_backs) std::reverse(plan.backs.begin(), plan.backs.end());
  plan.rotate_backs = profile.rotate_backs != (binding == Binding::ShortEdge);
  return plan;
}

}  // namespace vprint
