"""End-to-end checks: run vprint, render the result and look at it.

usage: cli_test.py <vprint> <case>
"""
import os
import re
import resource
import signal
import stat
import subprocess
import sys
import tempfile
import time

from PIL import Image, ImageChops

VPRINT, CASE = os.path.abspath(sys.argv[1]), sys.argv[2]
PRINTABLE = (10, 9, 10, 15)  # left, top, right, bottom margins in points


def run(*args, ok=True):
    p = subprocess.run([VPRINT, *args], capture_output=True, text=True, timeout=30)
    if ok:
        assert p.returncode == 0, p.stderr
    return p


def make_pdf(path, count, size=(595, 842), body=""):
    """Each page shows its number large in the middle and a solid square top-left."""
    w, h = size
    ps = "%!PS\n" + "".join(
        f"<< /PageSize [{w} {h}] >> setpagedevice\n"
        f"0 0 0 setrgbcolor 40 {h - 100} 60 60 rectfill\n{body}\n"
        f"/Helvetica-Bold findfont 120 scalefont setfont\n"
        f"{w / 2 - 60} {h / 2 - 40} moveto (N{i}) show showpage\n"
        for i in range(1, count + 1))
    subprocess.run(["gs", "-q", "-dSAFER", "-dBATCH", "-dNOPAUSE", "-sDEVICE=pdfwrite",
                    "-dAutoRotatePages=/None", f"-sOutputFile={path}", "-"],
                   input=ps.encode(), check=True, timeout=30)


def texts(path):
    out = subprocess.run(["pdftotext", "-raw", path, "-"], capture_output=True, text=True, check=True).stdout
    return [re.findall(r"N\d+", page) for page in out.split("\f")[:-1]]


def render(path, dpi=72):
    with tempfile.TemporaryDirectory() as d:
        subprocess.run(["pdftoppm", "-r", str(dpi), path, d + "/p"], check=True, timeout=30)
        return [Image.open(os.path.join(d, f)).convert("L").copy() for f in sorted(os.listdir(d))]


def ink(img):
    return ImageChops.invert(img).point(lambda v: 255 if v > 60 else 0).getbbox()


def square(img):
    """Centre of the solid square, as a fraction of the sheet."""
    small = img.resize((img.width // 4, img.height // 4), Image.BOX)
    # Skip the middle band, where the large page number is.
    rows = [y for y in range(small.height) if not 0.35 < y / small.height < 0.65]
    pts = [(x, y) for x in range(small.width) for y in rows if small.getpixel((x, y)) < 5]
    assert pts, "no solid square found"
    return (sum(p[0] for p in pts) / len(pts) / small.width, sum(p[1] for p in pts) / len(pts) / small.height)


def nup():
    make_pdf("in.pdf", 5)
    run("--nup", "4", "--border", "-o", "out.pdf", "in.pdf")
    assert texts("out.pdf") == [["N1", "N2", "N3", "N4"], ["N5"]], texts("out.pdf")
    x0, y0, x1, y1 = ink(render("out.pdf")[0])
    assert x0 >= PRINTABLE[0] - 1 and y0 >= PRINTABLE[1] - 1, (x0, y0)
    assert x1 <= 596 - PRINTABLE[2] + 1 and y1 <= 842 - PRINTABLE[3] + 1, (x1, y1)
    run("--nup", "2", "--pages", "2-3,5", "-o", "two.pdf", "in.pdf")
    assert [sorted(t) for t in texts("two.pdf")] == [["N2", "N3"], ["N5"]], texts("two.pdf")


def single():
    make_pdf("in.pdf", 2)
    run("-o", "out.pdf", "in.pdf")
    for a, b in zip(render("in.pdf"), render("out.pdf")):
        diff = ImageChops.difference(a, b.crop((0, 0) + a.size))
        assert sum(diff.histogram()[128:]) < 0.002 * a.width * a.height, "page moved or scaled"


def rotated():
    """/Rotate, an off-origin crop box and a smaller trim box must not move or turn the content."""
    make_pdf("in.pdf", 1)
    data = open("in.pdf", "rb").read()
    new, n = re.subn(rb"/MediaBox\s*\[[^\]]*\]",
                     b"/MediaBox [0 0 595 842]/CropBox [20 200 575 822]/TrimBox [60 240 535 782]/Rotate 90", data)
    assert n == 1
    open("rot.pdf", "wb").write(new)
    run("-o", "out.pdf", "rot.pdf")
    want, got = render("rot.pdf")[0], render("out.pdf")[0]
    assert want.width > want.height and got.width < got.height
    got = got.rotate(-90, expand=True)  # landscape pages are turned counter-clockwise onto the paper
    bw, bg = ink(want), ink(got)
    assert abs((bw[2] - bw[0]) - (bg[2] - bg[0])) <= 2 and abs((bw[3] - bw[1]) - (bg[3] - bg[1])) <= 2, (bw, bg)
    crop = ImageChops.difference(want.crop(bw), got.crop((bg[0], bg[1], bg[0] + bw[2] - bw[0], bg[1] + bw[3] - bw[1])))
    assert sum(crop.histogram()[128:]) < 0.03 * crop.width * crop.height, "content turned the wrong way"


def stitch(path, cols, rows, overlap_pt, dpi=72):
    """Assembles tiles the way a person would: trim, then lay over the strip."""
    k = dpi / 72
    tiles = render(path, dpi)
    assert len(tiles) == cols * rows, len(tiles)
    box = tuple(round(v * k) for v in (10, 9, 595.276 - 10, 841.89 - 15))
    w, h = 575.276 * k, 817.89 * k
    whole = Image.new("L", (round(cols * w - (cols - 1) * overlap_pt * k),
                            round(rows * h - (rows - 1) * overlap_pt * k)), 255)
    for i, t in enumerate(tiles):
        r, c = divmod(i, cols)
        whole.paste(t.crop(box), (round(c * (w - overlap_pt * k)), round(r * (h - overlap_pt * k))))
    return whole


def poster():
    # A diagonal line crosses every seam, so any misalignment shows.
    make_pdf("in.pdf", 1, body="3 setlinewidth 20 20 moveto 575 822 lineto stroke")
    run("--poster", "2x2", "-o", "out.pdf", "in.pdf")
    ov = 10 * 72 / 25.4
    whole = stitch("out.pdf", 2, 2, ov)
    scale = min((2 * 575.276 - ov) / 595, (2 * 817.89 - ov) / 842)
    want = render("in.pdf", 72 * scale)[0]
    canvas = Image.new("L", whole.size, 255)
    canvas.paste(want, (round((whole.width - want.width) / 2), round((whole.height - want.height) / 2)))
    # Blur by shrinking: hides one-pixel rounding and the thin trim lines.
    small = [i.resize((i.width // 6, i.height // 6), Image.BOX) for i in (whole, canvas)]
    bad = sum(ImageChops.difference(*small).histogram()[110:])
    assert bad < 0.002 * small[0].width * small[0].height, f"{bad} mismatching cells"


def poster_size():
    make_pdf("in.pdf", 1)
    run("--poster", "a2", "-o", "out.pdf", "in.pdf")
    # A2 is 200%: the 60 pt square must come out 120 pt wide.
    boxes = []
    for page in render("out.pdf"):
        dark = page.point(lambda v: 255 if v < 5 else 0).getbbox()
        if dark:
            boxes.append(dark)
    assert any(abs((b[2] - b[0]) - 120) <= 2 for b in boxes), boxes


def duplex():
    make_pdf("in.pdf", 7)
    run("--duplex", "long", "-o", "out.pdf", "in.pdf")
    assert texts("out-front.pdf") == [["N1"], ["N3"], ["N5"], ["N7"]], texts("out-front.pdf")
    assert texts("out-back.pdf") == [["N2"], ["N4"], ["N6"], []], texts("out-back.pdf")
    x, y = square(render("out-back.pdf")[0])
    assert x < 0.3 and y < 0.3, (x, y)
    run("--duplex", "short", "-o", "s.pdf", "in.pdf")
    x, y = square(render("s-back.pdf")[0])
    assert x > 0.7 and y > 0.7, (x, y)
    x, y = square(render("s-front.pdf")[0])
    assert x < 0.3 and y < 0.3, (x, y)
    run("--duplex", "long", "--nup", "2", "-o", "n.pdf", "in.pdf")
    assert [sorted(t) for t in texts("n-front.pdf")] == [["N1", "N2"], ["N5", "N6"]], texts("n-front.pdf")
    assert [sorted(t) for t in texts("n-back.pdf")] == [["N3", "N4"], ["N7"]], texts("n-back.pdf")
    run("--duplex", "long", "--sheets", "3-", "--pass", "back", "-o", "r.pdf", "in.pdf")
    assert texts("r-back.pdf") == [["N6"], []] and not os.path.exists("r-front.pdf")


def duplex_margins():
    """Backs turned for the short edge must stay inside the uneven printable area."""
    make_pdf("in.pdf", 32)
    for paper, width, height in ("a4", 595.276, 841.89), ("letter", 612, 792):
        for n in 1, 2, 4, 6, 8, 9, 16:
            for edge in "long", "short":
                run("--duplex", edge, "--nup", str(n), "--border", "--paper", paper, "-o", "d.pdf", "in.pdf")
                for side in "front", "back":
                    out = subprocess.run(["gs", "-q", "-dSAFER", "-dBATCH", "-dNOPAUSE", "-dLastPage=1",
                                          "-sDEVICE=bbox", f"d-{side}.pdf"], capture_output=True, text=True, timeout=30)
                    x0, y0, x1, y1 = map(float, re.search(r"%%HiRes\S+ (.*)", out.stderr)[1].split())
                    left, top, right, bottom = PRINTABLE
                    assert x0 >= left - .1 and y0 >= bottom - .1 and x1 <= width - right + .1 \
                        and y1 <= height - top + .1, (paper, n, edge, side, x0, y0, x1, y1)


def duplex_edges():
    """A full-size page keeps its place on the paper, up to the very edge, also on turned backs."""
    make_pdf("in.pdf", 2, size=(595.276, 841.89), body="200 1 100 4 rectfill 200 836 50 4 rectfill")
    for extra in [], ["--border"]:
        run("--duplex", "long", *extra, "-o", "l.pdf", "in.pdf")
        run("--duplex", "short", *extra, "-o", "s.pdf", "in.pdf")
        want, got = render("l-back.pdf", 144)[0], render("s-back.pdf", 144)[0].rotate(180)
        # The border is not compared: it follows the printable area, which is uneven.
        for box in (390, 0, 610, 16), (390, 1666, 610, 1684), (60, 100, 1130, 1580):
            diff = ImageChops.difference(want.crop(box), got.crop(box))
            assert want.crop(box).getextrema()[0] < 50 and sum(diff.histogram()[128:]) < 0.01 * diff.width * diff.height, box


def saving_pairs():
    """Fronts and backs belong together: both files are replaced, or none."""
    make_pdf("one.pdf", 1)
    make_pdf("noise.pdf", 1, body="/Helvetica findfont 6 scalefont setfont " + "".join(
        f"{i % 500} {i * 7 % 800} moveto ({i * 2654435761 % 2**32:x}) show " for i in range(4000)))
    subprocess.run(["pdfunite", "one.pdf", "noise.pdf", "in.pdf"], check=True, timeout=30)

    def reset():
        for side in "front", "back":
            open(f"p-{side}.pdf", "w").write("old")

    def limited():
        signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
        resource.setrlimit(resource.RLIMIT_FSIZE, (12000, 12000))

    run("--duplex", "long", "-o", "full.pdf", "in.pdf")
    assert os.path.getsize("full-front.pdf") < 12000 < os.path.getsize("full-back.pdf")
    reset()
    p = subprocess.run([VPRINT, "--duplex", "long", "-o", "p.pdf", "in.pdf"], capture_output=True, text=True,
                       timeout=30, restore_signals=False, preexec_fn=limited)
    assert p.returncode == 1 and open("p-front.pdf").read() == open("p-back.pdf").read() == "old", p.stderr
    os.remove("p-back.pdf")
    os.mkdir("p-back.pdf")
    assert run("--duplex", "long", "-o", "p.pdf", "in.pdf", ok=False).returncode == 1
    assert open("p-front.pdf").read() == "old"
    os.rmdir("p-back.pdf")
    os.symlink("p-front.pdf", "p-back.pdf")
    p = run("--duplex", "long", "-o", "p.pdf", "in.pdf", ok=False)
    assert p.returncode == 1 and "same file" in p.stderr and open("p-front.pdf").read() == "old", p.stderr
    os.remove("p-back.pdf")
    reset()
    run("--duplex", "long", "-o", "p.pdf", "in.pdf")
    assert texts("p-front.pdf") == [["N1"]] and len(texts("p-back.pdf")) == 1
    assert not [f for f in os.listdir(".") if f.startswith("p-") and not f.endswith(".pdf")], os.listdir(".")


def interrupted():
    """Ctrl+C while saving with -o leaves the old file and nothing else."""
    make_pdf("in.pdf", 40, body="/Helvetica findfont 6 scalefont setfont " + "".join(
        f"{i % 500} {i * 7 % 800} moveto ({i * 2654435761 % 2**32:x}) show " for i in range(3000)))
    open("out.pdf", "w").write("old")
    names = set(os.listdir("."))
    stopped = 0
    for _ in range(20):
        p = subprocess.Popen([VPRINT, "-o", "out.pdf", "in.pdf"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        while p.poll() is None and set(os.listdir(".")) == names:
            pass
        p.send_signal(signal.SIGINT)
        code = p.wait(timeout=20)
        assert code in (0, 130) and set(os.listdir(".")) == names, (code, os.listdir("."))
        if code == 130:
            assert open("out.pdf", "rb").read() == b"old"
            stopped += 1
            if stopped == 3:
                return
        open("out.pdf", "w").write("old")
    assert stopped, "never interrupted in time"


def saving():
    """A failed write must be reported and leave the old file alone."""
    make_pdf("in.pdf", 40, body="".join(f"{i % 500} {i * 7 % 800} moveto ({i * 2654435761 % 2**32:x}) show "
                                       for i in range(300)).join(["/Helvetica findfont 9 scalefont setfont ", ""]))
    old = open("in.pdf", "rb").read()
    run("-o", "full.pdf", "in.pdf")
    full = os.path.getsize("full.pdf")

    def limited(limit):
        signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
        resource.setrlimit(resource.RLIMIT_FSIZE, (limit, limit))

    names = set(os.listdir("."))
    for limit in 0, 512, 4096, 64000, full - 1:
        assert limit < full
        p = subprocess.run([VPRINT, "-o", "in.pdf", "in.pdf"], capture_output=True, text=True, timeout=30,
                           restore_signals=False, preexec_fn=lambda: limited(limit))
        assert p.returncode == 1 and "cannot write" in p.stderr, (limit, p.returncode, p.stderr)
        assert open("in.pdf", "rb").read() == old and set(os.listdir(".")) == names, limit

    # Permissions, links and files that happen to have a similar name are kept.
    os.umask(0o022)
    open("in.pdf.partial", "w").write("mine")
    os.chmod("in.pdf", 0o600)
    os.symlink("in.pdf", "link.pdf")
    run("-o", "link.pdf", "in.pdf")
    assert os.path.islink("link.pdf") and len(texts("in.pdf")) == 40
    assert stat.S_IMODE(os.stat("in.pdf").st_mode) == 0o600
    assert open("in.pdf.partial").read() == "mine"
    run("-o", "new.pdf", "in.pdf")
    assert stat.S_IMODE(os.stat("new.pdf").st_mode) == 0o644


def printing():
    """Uses a stand-in for lp that keeps its arguments."""
    make_pdf("in.pdf", 4)
    os.makedirs("bin")
    os.makedirs("tmp")
    with open("bin/lp", "w") as f:
        f.write('#!/bin/sh\nfor a; do printf "%s\\n" "$a"; done >> "$LPLOG"\n')
    os.chmod("bin/lp", 0o755)
    env = dict(os.environ, PATH=os.getcwd() + "/bin:" + os.environ["PATH"], TMPDIR=os.getcwd() + "/tmp",
               LPLOG=os.getcwd() + "/lp.log")

    def start(*args):
        open("lp.log", "w").close()
        return subprocess.Popen([VPRINT, "-d", "fake", *args, os.path.abspath("in.pdf")], env=env, text=True,
                                stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)

    def jobs():
        return open("lp.log").read().count("-d\nfake\n")

    p = start("--duplex", "long", "--paper", "letter")
    p.communicate("\n", timeout=30)
    log = open("lp.log").read().splitlines()
    assert p.returncode == 0 and jobs() == 2 and os.listdir("tmp") == []
    for option in "media=Letter", "number-up=1", "print-scaling=none", "sides=one-sided":
        assert log.count(option) == 2, (option, log)
    assert "in.pdf (앞면)" in log and "in.pdf (뒷면)" in log, log
    p = start("--nup", "2")
    p.communicate(timeout=30)
    assert "sides=one-sided" not in open("lp.log").read() and "media=A4" in open("lp.log").read()

    for sent in signal.SIGINT, signal.SIGTERM, signal.SIGHUP, None:
        p = start("--duplex", "long")
        seen = ""
        while "Ctrl+C" not in seen:  # the prompt
            char = p.stdout.read(1)
            assert char, "ended without a prompt: " + p.stderr.read()
            seen += char
        time.sleep(0.2)
        if sent:
            p.send_signal(sent)
            assert p.wait(timeout=10) == 130
        else:
            p.stdin.close()
            assert p.wait(timeout=10) == 1
        assert jobs() == 1 and os.listdir("tmp") == [], (sent, os.listdir("tmp"))


def annotations():
    """Stamps and filled form fields live outside the page content."""
    make_pdf("in.pdf", 1)
    data = open("in.pdf", "rb").read()
    form = b"0 0 1 rg 0 0 100 100 re f"
    extra = (b"\n900 0 obj <</Type/Annot/Subtype/Stamp/F 4/Rect[400 100 500 200]/AP<</N 901 0 R>>>> endobj\n"
             b"901 0 obj <</Type/XObject/Subtype/Form/BBox[0 0 100 100]/Length %d>> stream\n%s\nendstream endobj\n"
             % (len(form), form))
    data, n = re.subn(rb"/MediaBox", b"/Annots[900 0 R]/MediaBox", data)
    assert n == 1
    cut = data.rindex(b"trailer") if b"trailer" in data else len(data)
    open("ann.pdf", "wb").write(data[:cut] + extra + data[cut:])  # qpdf rebuilds the table
    run("-o", "out.pdf", "ann.pdf")
    page = render("out.pdf")[0]
    assert page.getpixel((450, 692)) < 128, "the stamp was lost"


def errors():
    make_pdf("in.pdf", 2)
    for args, code in ([["in.pdf"], 2], [["--nup", "3", "-o", "x.pdf", "in.pdf"], 1],
                       [["--nup", "2", "--poster", "2x2", "-o", "x.pdf", "in.pdf"], 2],
                       [["--poster", "0x2", "-o", "x.pdf", "in.pdf"], 1],
                       [["--pages", "3", "-o", "x.pdf", "in.pdf"], 2],
                       [["--sheets", "1", "-o", "x.pdf", "in.pdf"], 2],
                       [["--pages", "2-0", "-o", "x.pdf", "in.pdf"], 2], [["--pages", "", "-o", "x.pdf", "in.pdf"], 2],
                       [["--pages", "1,", "-o", "x.pdf", "in.pdf"], 2],
                       [["--duplex", "long", "--sheets", "1-0", "-o", "x.pdf", "in.pdf"], 2],
                       [["-o", "x.pdf", "missing.pdf"], 1], [["-o", "no/dir/x.pdf", "in.pdf"], 1]):
        p = run(*args, ok=False)
        assert p.returncode == code and p.stderr.startswith("vprint: "), (args, p.returncode, p.stderr)
    open("junk.pdf", "w").write("not a pdf")
    assert run("-o", "x.pdf", "junk.pdf", ok=False).returncode == 1
    assert sorted(os.listdir(".")) == ["in.pdf", "junk.pdf"], os.listdir(".")


with tempfile.TemporaryDirectory() as work:
    os.chdir(work)
    globals()[CASE]()
    os.chdir("/")
