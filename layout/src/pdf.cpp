#include "vprint/pdf.hpp"

#include <algorithm>
#include <cstdio>
#include <map>
#include <set>
#include <stdexcept>

#define POINTERHOLDER_TRANSITION 4  // std::shared_ptr only
#include <qpdf/QPDF.hh>
#include <qpdf/QPDFAcroFormDocumentHelper.hh>
#include <qpdf/QPDFPageDocumentHelper.hh>
#include <qpdf/QPDFPageObjectHelper.hh>
#include <qpdf/QPDFWriter.hh>
#include <qpdf/QUtil.hh>

namespace vprint {
namespace {

std::string num(double v) { return QUtil::double_to_string(v, 5); }

std::string cm(const Matrix& m) {
  return num(m.a) + " " + num(m.b) + " " + num(m.c) + " " + num(m.d) + " " + num(m.e) + " " +
         num(m.f) + " cm\n";
}

std::string sheetContent(const Sheet& sheet, const std::vector<Matrix>& to_origin) {
  std::string s;
  for (const Placement& p : sheet.pages) {
    s += "q " + num(p.clip.x0) + " " + num(p.clip.y0) + " " + num(p.clip.width()) + " " +
         num(p.clip.height()) + " re W n\n" + cm(to_origin.at(p.page).then(p.matrix)) + "/P" +
         std::to_string(p.page) + " Do Q\n";
  }
  if (!sheet.lines.empty()) {
    s += "q 0.5 G 0.4 w\n";
    for (const Line& l : sheet.lines)
      s += num(l.x0) + " " + num(l.y0) + " m " + num(l.x1) + " " + num(l.y1) + " l S\n";
    s += "Q\n";
  }
  for (const Label& l : sheet.labels) {
    const double width = 3.6 * static_cast<double>(l.text.size()) + 4;
    const Matrix m = l.vertical ? Matrix{0, 1, -1, 0, l.x, l.y} : Matrix{1, 0, 0, 1, l.x, l.y};
    s += "q " + cm(m) + "1 g -2 -2 " + num(width) + " 10 re f 0.3 g BT /VPF 7 Tf (" + l.text +
         ") Tj ET Q\n";
  }
  return s;
}

}  // namespace

struct PdfSource::Impl {
  // Mutable: qpdf has no const API, though writing does not alter the source.
  mutable QPDF pdf;
  std::vector<QPDFObjectHandle> forms;
  std::vector<Size> sizes;
  std::vector<Matrix> to_origin;  // moves each form's visible box to (0,0)
};

PdfSource::PdfSource(const std::string& path, const std::vector<int>& pages)
    : impl_(std::make_unique<Impl>()) {
  QPDF& pdf = impl_->pdf;
  pdf.setSuppressWarnings(true);
  pdf.processFile(path.c_str());

  // Form fields and stamps live in annotations, which page forms leave out.
  QPDFPageDocumentHelper doc(pdf);
  QPDFAcroFormDocumentHelper(pdf).generateAppearancesIfNeeded();
  doc.flattenAnnotations(an_print);
  doc.pushInheritedAttributesToPage();

  std::vector<QPDFPageObjectHelper> all = doc.getAllPages();
  std::vector<int> wanted = pages;
  if (wanted.empty())
    for (size_t i = 0; i < all.size(); ++i) wanted.push_back(static_cast<int>(i));

  for (int index : wanted) {
    if (index < 0 || index >= static_cast<int>(all.size()))
      throw std::out_of_range("page " + std::to_string(index + 1) + " does not exist");
    // Paint what a viewer shows: the crop box, not the trim box.
    QPDFPageObjectHelper& page = all[static_cast<size_t>(index)];
    QPDFObjectHandle form = page.getFormXObjectForPage();
    form.getDict().replaceKey("/BBox", page.getCropBox().shallowCopy());

    const QPDFObjectHandle::Rectangle box = form.getDict().getKey("/BBox").getArrayAsRectangle();
    Matrix m;
    QPDFObjectHandle matrix = form.getDict().getKey("/Matrix");
    if (matrix.isMatrix()) {
      const QPDFObjectHandle::Matrix v = matrix.getArrayAsMatrix();
      m = {v.a, v.b, v.c, v.d, v.e, v.f};
    }
    const double xs[] = {box.llx, box.urx}, ys[] = {box.lly, box.ury};
    double x0 = 1e30, y0 = 1e30, x1 = -1e30, y1 = -1e30;
    for (double x : xs)
      for (double y : ys) {
        const double px = m.a * x + m.c * y + m.e, py = m.b * x + m.d * y + m.f;
        x0 = std::min(x0, px), x1 = std::max(x1, px);
        y0 = std::min(y0, py), y1 = std::max(y1, py);
      }
    impl_->forms.push_back(pdf.makeIndirectObject(form));
    impl_->sizes.push_back({x1 - x0, y1 - y0});
    impl_->to_origin.push_back({1, 0, 0, 1, -x0, -y0});
  }
}

PdfSource::~PdfSource() = default;

const std::vector<Size>& PdfSource::pageSizes() const { return impl_->sizes; }

void PdfSource::write(const std::string& path, const std::vector<Sheet>& sheets,
                      const std::vector<int>& order, const Paper& paper, bool rotate180) const {
  QPDF out;
  out.emptyPDF();
  QPDFPageDocumentHelper doc(out);
  QPDFObjectHandle font = out.makeIndirectObject(QPDFObjectHandle::parse(
      "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>"));
  std::map<int, QPDFObjectHandle> copied;  // each source page is stored once

  for (int index : order) {
    std::string content;
    QPDFObjectHandle xobjects = QPDFObjectHandle::newDictionary();
    if (index >= 0) {
      const Sheet& sheet = sheets.at(static_cast<size_t>(index));
      content = sheetContent(sheet, impl_->to_origin);
      if (rotate180) content = "q " + cm({-1, 0, 0, -1, paper.size.w, paper.size.h}) + content + "Q\n";
      for (const Placement& p : sheet.pages) {
        auto it = copied.find(p.page);
        if (it == copied.end())
          it = copied.emplace(p.page, out.copyForeignObject(impl_->forms.at(p.page))).first;
        xobjects.replaceKey("/P" + std::to_string(p.page), it->second);
      }
    }
    QPDFObjectHandle page = QPDFObjectHandle::parse("<< /Type /Page /Resources << /Font << >> >> >>");
    page.replaceKey("/MediaBox", QPDFObjectHandle::newArray(QPDFObjectHandle::Rectangle(
                                     0, 0, paper.size.w, paper.size.h)));
    page.getKey("/Resources").replaceKey("/XObject", xobjects);
    page.getKey("/Resources").getKey("/Font").replaceKey("/VPF", font);
    page.replaceKey("/Contents", out.newStream(content));
    doc.addPage(QPDFPageObjectHelper(out.makeIndirectObject(page)), false);
  }

  // Never leave a half-written file under the final name.
  const std::string partial = path + ".partial";
  try {
    QPDFWriter writer(out, partial.c_str());
    writer.setObjectStreamMode(qpdf_o_generate);
    writer.write();
  } catch (...) {
    std::remove(partial.c_str());
    throw;
  }
  if (std::rename(partial.c_str(), path.c_str()) != 0) {
    std::remove(partial.c_str());
    throw std::runtime_error("cannot write " + path);
  }
}

}  // namespace vprint
