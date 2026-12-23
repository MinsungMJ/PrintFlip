// Reads source pages from a PDF and writes laid-out sheets as a new PDF.
#pragma once

#include <memory>
#include <string>
#include <vector>

#include "vprint/layout.hpp"

namespace vprint {

class PdfSource {
 public:
  // `pages` holds 0-based page numbers to use; empty means all pages.
  explicit PdfSource(const std::string& path, const std::vector<int>& pages = {});
  ~PdfSource();

  // Sizes as displayed, after /Rotate and the crop box.
  const std::vector<Size>& pageSizes() const;

  // Writes sheets[order[i]] as page i; -1 writes a blank page.
  void write(const std::string& path, const std::vector<Sheet>& sheets,
             const std::vector<int>& order, const Paper& paper, bool rotate180 = false) const;

 private:
  struct Impl;
  std::unique_ptr<Impl> impl_;
};

}  // namespace vprint
