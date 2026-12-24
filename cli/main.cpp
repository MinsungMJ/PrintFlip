// vprint: N-up, posters and manual duplex for printers that lack them.
#include <sys/wait.h>
#include <unistd.h>

#include <cerrno>
#include <csignal>
#include <cstdlib>
#include <iostream>
#include <map>
#include <numeric>
#include <optional>
#include <stdexcept>
#include <string>
#include <vector>

#include "vprint/layout.hpp"
#include "vprint/pdf.hpp"

using namespace vprint;

namespace {

const char kUsage[] = R"(사용법: vprint [옵션] 입력.pdf

결과 (하나 이상 필요)
  -o, --output 파일.pdf     결과를 PDF로 저장
                            (--duplex에서는 파일-front.pdf, 파일-back.pdf)
  -d, --printer 이름        CUPS 프린터로 출력

레이아웃 (--nup과 --poster는 함께 쓸 수 없음)
  --nup N                   한 장에 N쪽: 1 2 4 6 8 9 16
  --nup-order rows|columns  배치 순서 (기본 rows)
  --border                  쪽마다 테두리
  --poster 2x2              가로x세로 장수로 나눠 확대
  --poster a2               완성 크기에 맞춰 확대: a3 a2 a1 a0
  --overlap MM              포스터 겹침 폭 (기본 10)

수동 양면
  --duplex long|short       용지의 긴 변/짧은 변을 축으로 넘김
  --sheets A-B              용지 A~B장만 (걸림 뒤 다시 찍을 때)
  --pass front|back|both    한쪽 면만 출력 (기본 both)
  --reverse-backs           뒷면을 역순으로 출력
  --rotate-backs            뒷면을 180도 돌림

공통
  --pages 1-3,5             원본에서 사용할 쪽
  --paper a4|letter         용지 (기본 a4)
  -h, --help
)";

struct UsageError : std::runtime_error {
  using std::runtime_error::runtime_error;
};

int parseInt(const std::string& s, const std::string& what) {
  if (s.empty() || s.size() > 6 || s.find_first_not_of("0123456789") != std::string::npos)
    throw UsageError(what + ": 숫자가 아닙니다: " + s);
  return std::stoi(s);
}

// "3", "2-5" or "4-"; an open end is returned as 0.
std::pair<int, int> parseRange(const std::string& s, const std::string& what) {
  const size_t dash = s.find('-');
  const int first = parseInt(s.substr(0, dash), what);
  int last = first;
  const bool open = dash != std::string::npos && dash + 1 == s.size();
  if (dash != std::string::npos && !open) last = parseInt(s.substr(dash + 1), what);
  if (first < 1 || last < first) throw UsageError(what + ": 잘못된 범위: " + s);
  return {first, open ? 0 : last};
}

std::vector<int> parsePages(const std::string& s, int count) {
  std::vector<int> pages;
  for (size_t at = 0; at <= s.size();) {
    const size_t comma = std::min(s.find(',', at), s.size());
    auto [first, last] = parseRange(s.substr(at, comma - at), "--pages");
    if (last == 0) last = count;
    if (first > count || last > count)
      throw UsageError("--pages: 원본은 " + std::to_string(count) + "쪽입니다");
    for (int p = first; p <= last; ++p) pages.push_back(p - 1);
    at = comma + 1;
  }
  return pages;
}

Size paperSize(const std::string& name) {
  static const std::map<std::string, Size> kSizes = {
      {"a4", {595.276, 841.890}},   {"letter", {612, 792}},       {"a3", {841.890, 1190.551}},
      {"a2", {1190.551, 1683.780}}, {"a1", {1683.780, 2383.937}}, {"a0", {2383.937, 3370.394}}};
  const auto it = kSizes.find(name);
  if (it == kSizes.end()) throw UsageError("알 수 없는 크기: " + name);
  return it->second;
}

// Set by Ctrl+C and the like, so that temporary files are still removed.
volatile std::sig_atomic_t interrupted = 0;

struct Cancelled : std::runtime_error {
  Cancelled() : std::runtime_error("출력을 취소했습니다") {}
};

void catchSignals() {
  // No SA_RESTART: a signal must also end the wait for the Enter key.
  struct sigaction action = {};
  action.sa_handler = [](int) { interrupted = 1; };
  for (int s : {SIGINT, SIGTERM, SIGHUP}) sigaction(s, &action, nullptr);
}

void stopIfInterrupted() {
  if (interrupted) throw Cancelled();
}

void sendToPrinter(const std::string& printer, const std::string& path, const std::string& title,
                   const std::vector<std::string>& options) {
  stopIfInterrupted();
  std::vector<std::string> args = {"lp", "-d", printer, "-t", title};
  for (const std::string& o : options) args.insert(args.end(), {"-o", o});
  args.insert(args.end(), {"--", path});
  std::vector<char*> argv;
  for (std::string& a : args) argv.push_back(a.data());
  argv.push_back(nullptr);

  const pid_t pid = fork();
  if (pid < 0) throw std::runtime_error("lp를 실행할 수 없습니다");
  if (pid == 0) {
    execvp("lp", argv.data());
    _exit(127);
  }
  int status = 0;
  while (waitpid(pid, &status, 0) < 0)
    if (errno != EINTR) throw std::runtime_error("lp의 결과를 알 수 없습니다");
  if (!WIFEXITED(status) || WEXITSTATUS(status) != 0)
    throw std::runtime_error("프린터로 보내지 못했습니다: " + printer);
}

// A private directory for files handed to lp, removed on exit.
class TempDir {
 public:
  TempDir() {
    const char* base = std::getenv("TMPDIR");
    path_ = std::string(base && *base ? base : "/tmp") + "/vprint-XXXXXX";
    if (!mkdtemp(path_.data())) throw std::runtime_error("임시 폴더를 만들 수 없습니다");
  }
  ~TempDir() {
    for (const std::string& f : files_) unlink(f.c_str());
    rmdir(path_.c_str());
  }
  std::string file(const std::string& name) {
    files_.push_back(path_ + "/" + name);
    return files_.back();
  }

 private:
  std::string path_;
  std::vector<std::string> files_;
};

std::string withSuffix(const std::string& path, const std::string& suffix) {
  const bool pdf = path.size() > 4 && path.compare(path.size() - 4, 4, ".pdf") == 0;
  return (pdf ? path.substr(0, path.size() - 4) : path) + suffix + ".pdf";
}

int run(int argc, char** argv) {
  std::string input, output, printer, pass = "both";
  NupOptions nup;
  PosterOptions poster;
  Paper paper;
  ManualDuplexProfile profile;
  Binding binding = Binding::LongEdge;
  std::optional<std::string> pages;
  std::string media = "A4";
  std::pair<int, int> sheet_range{1, 0};
  bool use_nup = false, use_poster = false, duplex = false, duplex_only_option = false;

  for (int i = 1; i < argc; ++i) {
    const std::string a = argv[i];
    auto value = [&]() -> std::string {
      if (i + 1 >= argc) throw UsageError(a + ": 값이 필요합니다");
      return argv[++i];
    };
    if (a == "-h" || a == "--help") {
      std::cout << kUsage;
      return 0;
    } else if (a == "-o" || a == "--output") {
      output = value();
    } else if (a == "-d" || a == "--printer") {
      printer = value();
    } else if (a == "--pages") {
      pages = value();
    } else if (a == "--paper") {
      const std::string v = value();
      if (v != "a4" && v != "letter") throw UsageError("--paper: a4 또는 letter");
      paper.size = paperSize(v);
      media = v == "a4" ? "A4" : "Letter";
    } else if (a == "--nup") {
      nup.per_sheet = parseInt(value(), a);
      use_nup = true;
    } else if (a == "--nup-order") {
      const std::string v = value();
      if (v != "rows" && v != "columns") throw UsageError(a + ": rows 또는 columns");
      nup.columns_first = v == "columns";
    } else if (a == "--border") {
      nup.border = true;
    } else if (a == "--poster") {
      const std::string v = value();
      const size_t x = v.find('x');
      if (x != std::string::npos) {
        poster.cols = parseInt(v.substr(0, x), a);
        poster.rows = parseInt(v.substr(x + 1), a);
      } else {
        poster.target = paperSize(v);
      }
      use_poster = true;
    } else if (a == "--overlap") {
      poster.overlap = parseInt(value(), a) * kPointsPerMm;
    } else if (a == "--duplex") {
      const std::string v = value();
      if (v != "long" && v != "short") throw UsageError(a + ": long 또는 short");
      binding = v == "long" ? Binding::LongEdge : Binding::ShortEdge;
      duplex = true;
    } else if (a == "--sheets") {
      sheet_range = parseRange(value(), a);
      duplex_only_option = true;
    } else if (a == "--pass") {
      pass = value();
      if (pass != "front" && pass != "back" && pass != "both")
        throw UsageError(a + ": front, back 또는 both");
      duplex_only_option = true;
    } else if (a == "--reverse-backs") {
      profile.reverse_backs = duplex_only_option = true;
    } else if (a == "--rotate-backs") {
      profile.rotate_backs = duplex_only_option = true;
    } else if (a.size() > 1 && a[0] == '-') {
      throw UsageError("알 수 없는 옵션: " + a);
    } else if (input.empty()) {
      input = a;
    } else {
      throw UsageError("입력 파일은 하나만 지정할 수 있습니다");
    }
  }
  if (input.empty()) throw UsageError("입력 PDF가 필요합니다");
  if (output.empty() && printer.empty()) throw UsageError("-o 또는 -d가 필요합니다");
  if (use_nup && use_poster) throw UsageError("--nup과 --poster는 함께 쓸 수 없습니다");
  if (duplex && use_poster) throw UsageError("포스터는 한 면으로만 출력합니다");
  if (duplex_only_option && !duplex)
    throw UsageError("--sheets, --pass, --reverse-backs, --rotate-backs에는 --duplex가 필요합니다");

  std::vector<int> wanted;
  if (pages) wanted = parsePages(*pages, static_cast<int>(PdfSource(input).pageSizes().size()));
  const PdfSource source(input, wanted);
  if (source.pageSizes().empty()) throw std::runtime_error("출력할 쪽이 없습니다");
  const std::vector<Sheet> sheets = use_poster ? layoutPoster(source.pageSizes(), paper, poster)
                                               : layoutNup(source.pageSizes(), paper, nup);

  // The sheets are laid out already, so CUPS must not arrange or scale them again.
  std::vector<std::string> options = {"media=" + media, "number-up=1", "print-scaling=none"};
  if (duplex || use_poster) options.push_back("sides=one-sided");
  // Only the name: other users of the printer can see job titles.
  const std::string title = input.substr(input.rfind('/') + 1);

  catchSignals();
  TempDir temp;
  if (!duplex) {
    std::vector<int> order(sheets.size());
    std::iota(order.begin(), order.end(), 0);
    const std::string path = output.empty() ? temp.file("job.pdf") : output;
    source.write({{path, order}}, sheets, paper, stopIfInterrupted);
    std::cout << "용지 " << order.size() << "장\n";
    if (!printer.empty()) sendToPrinter(printer, path, title, options);
    return 0;
  }

  const DuplexPlan plan = planDuplex(static_cast<int>(sheets.size()), binding, profile,
                                     sheet_range.first, sheet_range.second);
  const std::string front = output.empty() ? temp.file("front.pdf") : withSuffix(output, "-front");
  const std::string back = output.empty() ? temp.file("back.pdf") : withSuffix(output, "-back");
  std::vector<PdfSource::Output> outputs;
  if (pass != "back") outputs.push_back({front, plan.fronts});
  if (pass != "front") outputs.push_back({back, plan.backs, plan.rotate_backs});
  source.write(outputs, sheets, paper, stopIfInterrupted);
  std::cout << "용지 " << plan.fronts.size() << "장\n";
  if (printer.empty()) return 0;

  if (pass != "back") sendToPrinter(printer, front, title + " (앞면)", options);
  if (pass == "both") {
    std::cout << "앞면이 모두 나오면 용지를 다시 넣으세요.\n"
                 "  1. 급지대에 남은 새 종이를 모두 뺍니다.\n"
                 "  2. 나온 용지를 순서 그대로 집어, 빈 면이 나를 향하게 듭니다.\n"
                 "  3. 프린터에서 먼저 나온 변을 아래로 해서 뒤쪽 급지대에 넣습니다.\n"
                 "     (세로 문서라면 뒤에서 봤을 때 글자가 거꾸로 서 있어야 맞습니다.)\n"
                 "계속하려면 Enter, 그만두려면 Ctrl+C: "
              << std::flush;
    std::string line;
    if (interrupted || !std::getline(std::cin, line)) throw Cancelled();
  }
  if (pass != "front") sendToPrinter(printer, back, title + " (뒷면)", options);
  return 0;
}

}  // namespace

int main(int argc, char** argv) {
  try {
    return run(argc, argv);
  } catch (const UsageError& e) {
    std::cerr << "vprint: " << e.what() << "\n자세한 사용법: vprint --help\n";
    return 2;
  } catch (const std::exception& e) {
    std::cerr << "vprint: " << e.what() << "\n";
    return interrupted ? 130 : 1;
  }
}
