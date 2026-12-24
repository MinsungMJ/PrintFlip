// Reads source pages from a PDF and writes laid-out sheets as a new PDF.
#pragma once

#include <functional>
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

  struct Output {
    std::string path;
    std::vector<int> order;  // page i shows sheets[order[i]]; -1 is a blank page
    bool turn = false;       // by 180 degrees, see turned()
  };
  // Existing files are replaced only once all outputs are complete. `poll` is called now and
  // then before that, and may throw to stop.
  void write(const std::vector<Output>& outputs, const std::vector<Sheet>& sheets,
             const Paper& paper, const std::function<void()>& poll = {}) const;

 private:
  struct Impl;
  std::unique_ptr<Impl> impl_;
};

}  // namespace vprint
