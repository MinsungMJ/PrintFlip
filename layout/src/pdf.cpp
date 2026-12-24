#include "vprint/pdf.hpp"

#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <cerrno>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <list>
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

// Is written next to the final file, and replaces it only when told to.
class SafeFile {
 public:
  explicit SafeFile(const std::string& path) : path_(path) {
    // Replace the file a link points to, not the link.
    std::error_code none;
    const std::filesystem::path target = std::filesystem::canonical(path, none);
    if (!none) path_ = target.string();
    if (std::filesystem::is_directory(path_, none)) {
      errno = EISDIR;
      fail();
    }

    std::string temp = path_ + ".XXXXXX";
    const int fd = mkstemp(temp.data());  // only the owner can read it
    if (fd < 0) fail();
    temp_ = temp;
    file_ = fdopen(fd, "wb");
    if (!file_) {
      close(fd);
      unlink(temp_.c_str());
      fail();
    }
  }
  SafeFile(const SafeFile&) = delete;
  SafeFile& operator=(const SafeFile&) = delete;
  ~SafeFile() {
    if (file_) std::fclose(file_);
    if (!temp_.empty()) unlink(temp_.c_str());
  }

  const std::string& path() const { return path_; }
  FILE* stream() { return file_; }

  // Makes sure that everything is on disk.
  void finish() {
    // qpdf does not report failed writes, but the stream remembers them.
    errno = 0;
    if (std::ferror(file_) || std::fflush(file_) != 0) fail();
    if (fchmod(fileno(file_), mode()) != 0 || fsync(fileno(file_)) != 0) fail();
    FILE* file = file_;
    file_ = nullptr;
    if (std::fclose(file) != 0) fail();
  }

  void replace() {
    if (std::rename(temp_.c_str(), path_.c_str()) != 0) fail();
    temp_.clear();
  }

 private:
  // That of the file being replaced, or the usual one for new files.
  mode_t mode() const {
    struct stat old;
    if (stat(path_.c_str(), &old) == 0) return old.st_mode & 0777;
    const mode_t mask = umask(0);
    umask(mask);
    return 0666 & ~mask;
  }
  [[noreturn]] void fail() const {
    throw std::runtime_error("cannot write " + path_ + (errno ? std::string(": ") + std::strerror(errno) : ""));
  }

  std::string path_, temp_;
  FILE* file_ = nullptr;
};

}  // namespace

struct PdfSource::Impl {
  // Mutable: qpdf has no const API, though writing does not alter the source.
  mutable QPDF pdf;
  std::vector<QPDFObjectHandle> forms;
  std::vector<Size> sizes;
  std::vector<Matrix> to_origin;  // moves each form's visible box to (0,0)

  void write(const Output& output, const std::vector<Sheet>& sheets, const Paper& paper,
             FILE* stream, const std::function<void()>& poll) const;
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

void PdfSource::write(const std::vector<Output>& outputs, const std::vector<Sheet>& sheets,
                      const Paper& paper, const std::function<void()>& poll) const {
  std::list<SafeFile> files;
  for (const Output& output : outputs) {
    files.emplace_back(output.path);
    // Links can make two names one file, and the second output would replace the first.
    for (const SafeFile& other : files)
      if (&other != &files.back() && other.path() == files.back().path())
        throw std::runtime_error("two outputs are the same file: " + other.path());
  }
  auto file = files.begin();
  for (const Output& output : outputs) {
    impl_->write(output, sheets, paper, file->stream(), poll);
    file->finish();
    ++file;
  }
  if (poll) poll();
  for (SafeFile& f : files) f.replace();
}

void PdfSource::Impl::write(const Output& output, const std::vector<Sheet>& sheets,
                            const Paper& paper, FILE* stream,
                            const std::function<void()>& poll) const {
  QPDF out;
  out.emptyPDF();
  QPDFPageDocumentHelper doc(out);
  QPDFObjectHandle font = out.makeIndirectObject(QPDFObjectHandle::parse(
      "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>"));
  std::map<int, QPDFObjectHandle> copied;  // each source page is stored once

  for (int index : output.order) {
    std::string content;
    QPDFObjectHandle xobjects = QPDFObjectHandle::newDictionary();
    if (index >= 0) {
      Sheet sheet = sheets.at(static_cast<size_t>(index));
      if (output.turn) sheet = turned(sheet, paper);
      content = sheetContent(sheet, to_origin);
      for (const Placement& p : sheet.pages) {
        auto it = copied.find(p.page);
        if (it == copied.end())
          it = copied.emplace(p.page, out.copyForeignObject(forms.at(p.page))).first;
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

  QPDFWriter writer(out, output.path.c_str(), stream, false);
  writer.setObjectStreamMode(qpdf_o_generate);
  if (poll)
    writer.registerProgressReporter(std::make_shared<QPDFWriter::FunctionProgressReporter>(
        [&poll](int) { poll(); }));
  writer.write();
}

}  // namespace vprint
