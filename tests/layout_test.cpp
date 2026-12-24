#include <cmath>
#include <cstdio>
#include <functional>
#include <stdexcept>
#include <utility>

#include "vprint/layout.hpp"

using namespace vprint;

static int failures = 0;
#define CHECK(x) \
  do { \
    if (!(x)) { std::printf("%s:%d: %s\n", __FILE__, __LINE__, #x); ++failures; } \
  } while (0)

static bool near(double a, double b, double tol = 0.01) { return std::fabs(a - b) < tol; }

static bool throws(const std::function<void()>& f) {
  try { f(); } catch (const std::invalid_argument&) { return true; }
  return false;
}

// The sheet box a placed page occupies.
static Rect boxOf(const Placement& p, Size s) {
  const Matrix& m = p.matrix;
  const double x = m.a * s.w + m.c * s.h + m.e, y = m.b * s.w + m.d * s.h + m.f;
  return {std::fmin(m.e, x), std::fmin(m.f, y), std::fmax(m.e, x), std::fmax(m.f, y)};
}

static bool inside(const Rect& in, const Rect& out) {
  return in.x0 > out.x0 - 0.01 && in.y0 > out.y0 - 0.01 && in.x1 < out.x1 + 0.01 && in.y1 < out.y1 + 0.01;
}

int main() {
  const Paper paper;
  const Size a4 = paper.size, a4_land{a4.h, a4.w};
  const Rect area = paper.printable();

  // Borders stay where the G1910 driver can print them. Its A4 is 595 x 842 points, slightly narrower than ours.
  const Rect driver{10, 15, 585, 833};
  for (Size size : {a4, a4_land, Size{300, 300}, Size{1000, 200}, Size{595, 842}}) {
    for (int n : {1, 2, 4, 6, 8, 9, 16}) {
      const Sheet sheet = layoutNup(std::vector<Size>(n, size), paper, {n, false, true, 6})[0];
      CHECK(static_cast<int>(sheet.lines.size()) == 4 * n);
      for (const Line& l : sheet.lines)
        for (const auto& [x, y] : {std::pair{l.x0, l.y0}, std::pair{l.x1, l.y1}})
          CHECK(x >= driver.x0 + 0.5 && x <= driver.x1 - 0.5 && y >= driver.y0 + 0.5 && y <= driver.y1 - 0.5);
    }
  }

  // Every page appears once, in order, inside the printable area, without overlap.
  for (Size size : {a4, a4_land, Size{300, 300}, Size{1000, 200}}) {
    for (int n : {2, 4, 6, 8, 9, 16}) {
      for (int count : {1, n - 1, n, n + 1, 3 * n}) {
        for (bool columns : {false, true}) {
          const auto sheets = layoutNup(std::vector<Size>(count, size), paper, {n, columns, false, 6});
          CHECK(static_cast<int>(sheets.size()) == (count + n - 1) / n);
          int next = 0;
          for (const Sheet& sheet : sheets) {
            for (size_t i = 0; i < sheet.pages.size(); ++i) {
              CHECK(sheet.pages[i].page == next++);
              const Rect a = boxOf(sheet.pages[i], size);
              CHECK(inside(a, area));
              for (size_t j = 0; j < i; ++j) {
                const Rect b = boxOf(sheet.pages[j], size);
                CHECK(a.x1 <= b.x0 + 0.01 || b.x1 <= a.x0 + 0.01 || a.y1 <= b.y0 + 0.01 || b.y1 <= a.y0 + 0.01);
              }
            }
          }
          CHECK(next == count);
        }
      }
    }
  }

  // Orientation: 2-up turns portrait pages, 4-up keeps them upright.
  CHECK(near(layoutNup({a4, a4}, paper, {2, false, false, 6})[0].pages[0].matrix.a, 0));
  CHECK(layoutNup({a4, a4}, paper, {4, false, false, 6})[0].pages[0].matrix.a > 0.4);
  {
    const auto rows = layoutNup({a4, a4, a4, a4}, paper, {4, false, false, 6})[0].pages;
    const auto cols = layoutNup({a4, a4, a4, a4}, paper, {4, true, false, 6})[0].pages;
    CHECK(rows[1].matrix.e > rows[0].matrix.e && near(rows[1].matrix.f, rows[0].matrix.f));
    CHECK(cols[1].matrix.f < cols[0].matrix.f && near(cols[1].matrix.e, cols[0].matrix.e));
  }

  // One page per sheet: same size stays at 100%, larger pages shrink to the printable area.
  CHECK(near(layoutNup({{595, 842}}, paper, {})[0].pages[0].matrix.a, 1));
  CHECK(near(layoutNup({a4_land}, paper, {})[0].pages[0].matrix.b, 1));
  CHECK(inside(boxOf(layoutNup({{1200, 1700}}, paper, {})[0].pages[0], {1200, 1700}), area));

  // Neighbouring poster tiles show the same poster, shifted by tile minus overlap.
  for (Size size : {a4, a4_land}) {
    PosterOptions o;
    o.cols = 3, o.rows = 2;
    const auto t = layoutPoster({size, size}, paper, o);
    CHECK(t.size() == 12);
    CHECK(near(t[0].pages[0].matrix.e - t[1].pages[0].matrix.e, area.width() - o.overlap));
    CHECK(near(t[3].pages[0].matrix.f - t[0].pages[0].matrix.f, area.height() - o.overlap));
    CHECK(t[6].pages[0].page == 1);
    CHECK(t[0].lines.empty() && t[4].lines.size() == 2);
  }
  {
    PosterOptions o;
    o.target = {841.890, 1190.551};  // A3 from A4 is a 141% enlargement
    const auto t = layoutPoster({a4}, paper, o);
    const Matrix& m = t[0].pages[0].matrix;
    CHECK(near(std::fmax(std::fabs(m.a), std::fabs(m.b)), 1.4142, 0.001));
    CHECK(t.size() == 4 || t.size() == 3);
  }

  // Manual duplex.
  {
    const DuplexPlan p = planDuplex(7, Binding::LongEdge, {});
    CHECK((p.fronts == std::vector<int>{0, 2, 4, 6}));
    CHECK((p.backs == std::vector<int>{1, 3, 5, -1}));
    CHECK(!p.rotate_backs && planDuplex(7, Binding::ShortEdge, {}).rotate_backs);
    const DuplexPlan r = planDuplex(7, Binding::LongEdge, {false, true, true});
    CHECK((r.backs == std::vector<int>{-1, 5, 3, 1}) && r.rotate_backs);
    const DuplexPlan s = planDuplex(8, Binding::LongEdge, {}, 2, 3);
    CHECK((s.fronts == std::vector<int>{2, 4}) && (s.backs == std::vector<int>{3, 5}));
    CHECK((planDuplex(1, Binding::LongEdge, {}).backs == std::vector<int>{-1}));
  }

  // Backs turned by 180 degrees; A4 and Letter.
  for (Size size : {Size{595.276, 841.890}, Size{612, 792}}) {
    Paper p;
    p.size = size;
    const Rect r = p.printable();
    NupOptions o;
    o.border = true;
    for (int n : {1, 2, 4}) {
      o.per_sheet = n;
      const Sheet t = turned(layoutNup(std::vector<Size>(4, size), p, o)[0], p);
      for (const Line& l : t.lines)
        CHECK(std::fmin(l.x0, l.x1) > r.x0 && std::fmax(l.x0, l.x1) < r.x1 &&
              std::fmin(l.y0, l.y1) > r.y0 && std::fmax(l.y0, l.y1) < r.y1);
      for (const Placement& q : t.pages) CHECK(inside(boxOf(q, size), n == 1 ? Rect{0, 0, size.w, size.h} : r));
    }
    // A page that had to be shrunk was fitted to the printable area, and stays there.
    const Size large{1200, 1700};
    CHECK(inside(boxOf(turned(layoutNup({large}, p, {})[0], p).pages[0], large), r));
    PosterOptions poster;
    poster.cols = poster.rows = 2;
    CHECK(throws([&] { turned(layoutPoster({size}, p, poster)[0], p); }));
  }

  CHECK(throws([&] { layoutNup({a4}, paper, {3, false, false, 6}); }));
  CHECK(throws([&] { layoutNup({{0, 10}}, paper, {}); }));
  CHECK(throws([&] { layoutPoster({a4}, paper, {}); }));
  CHECK(throws([&] { planDuplex(4, Binding::LongEdge, {}, 3, 0); }));

  if (failures) std::printf("%d check(s) failed\n", failures);
  return failures ? 1 : 0;
}
