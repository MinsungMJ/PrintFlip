#include "vprint_c.h"

#include <algorithm>
#include <exception>
#include <string>
#include <vector>

#include "vprint/layout.hpp"

struct VPLayout {
  std::vector<vprint::Sheet> sheets;
  std::string error;
  bool failed = false;
};

namespace {

// C++ exceptions must not reach Swift.
template <typename F>
VPLayout* guarded(const VPSize* pages, int count, F make) {
  auto* layout = new VPLayout;
  try {
    std::vector<vprint::Size> sizes;
    for (int i = 0; i < count; ++i) sizes.push_back({pages[i].w, pages[i].h});
    layout->sheets = make(sizes);
  } catch (const std::exception& e) {
    layout->error = e.what();
    layout->failed = true;
  }
  return layout;
}

vprint::Paper paperOf(VPSize size) {
  vprint::Paper paper;
  paper.size = {size.w, size.h};
  return paper;
}

const vprint::Sheet& at(const VPLayout* layout, int sheet) {
  return layout->sheets[static_cast<size_t>(sheet)];
}

}  // namespace

VPLayout* vp_nup(const VPSize* pages, int count, VPSize paper, int per_sheet, bool columns_first,
                 bool border) {
  return guarded(pages, count, [&](const std::vector<vprint::Size>& sizes) {
    vprint::NupOptions o;
    o.per_sheet = per_sheet;
    o.columns_first = columns_first;
    o.border = border;
    return vprint::layoutNup(sizes, paperOf(paper), o);
  });
}

VPLayout* vp_poster(const VPSize* pages, int count, VPSize paper, int cols, int rows, VPSize target,
                    double overlap) {
  return guarded(pages, count, [&](const std::vector<vprint::Size>& sizes) {
    vprint::PosterOptions o;
    o.cols = cols;
    o.rows = rows;
    o.target = {target.w, target.h};
    o.overlap = overlap;
    return vprint::layoutPoster(sizes, paperOf(paper), o);
  });
}

void vp_free(VPLayout* layout) { delete layout; }
const char* vp_error(const VPLayout* l) { return l->failed ? l->error.c_str() : nullptr; }
int vp_sheet_count(const VPLayout* l) { return static_cast<int>(l->sheets.size()); }
int vp_page_count(const VPLayout* l, int s) { return static_cast<int>(at(l, s).pages.size()); }
int vp_line_count(const VPLayout* l, int s) { return static_cast<int>(at(l, s).lines.size()); }
int vp_label_count(const VPLayout* l, int s) { return static_cast<int>(at(l, s).labels.size()); }

VPPlacement vp_page(const VPLayout* l, int s, int i) {
  const vprint::Placement& p = at(l, s).pages[static_cast<size_t>(i)];
  const vprint::Matrix& m = p.matrix;
  return {p.page, m.a, m.b, m.c, m.d, m.e, m.f, {p.clip.x0, p.clip.y0, p.clip.x1, p.clip.y1}};
}

VPRect vp_line(const VPLayout* l, int s, int i) {
  const vprint::Line& line = at(l, s).lines[static_cast<size_t>(i)];
  return {line.x0, line.y0, line.x1, line.y1};
}

VPLabel vp_label(const VPLayout* l, int s, int i) {
  const vprint::Label& label = at(l, s).labels[static_cast<size_t>(i)];
  return {label.x, label.y, label.vertical, label.text.c_str()};
}

VPLayout* vp_turned(const VPLayout* layout, VPSize paper) {
  return guarded(nullptr, 0, [&](const std::vector<vprint::Size>&) {
    std::vector<vprint::Sheet> sheets;
    for (const vprint::Sheet& s : layout->sheets) sheets.push_back(vprint::turned(s, paperOf(paper)));
    return sheets;
  });
}

int vp_duplex(int sides, bool short_edge, int first, int last, int* fronts, int* backs,
              bool* rotate_backs) {
  try {
    const vprint::DuplexPlan plan = vprint::planDuplex(
        sides, short_edge ? vprint::Binding::ShortEdge : vprint::Binding::LongEdge, {}, first, last);
    std::copy(plan.fronts.begin(), plan.fronts.end(), fronts);
    std::copy(plan.backs.begin(), plan.backs.end(), backs);
    *rotate_backs = plan.rotate_backs;
    return static_cast<int>(plan.fronts.size());
  } catch (const std::exception&) {
    return -1;
  }
}
