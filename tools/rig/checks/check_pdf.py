# tools/rig/checks/check_pdf.py
"""Records room, the PDF reader (services/PdfReader.qml, modules/pdf):
a PDF made here by hand opens with its page count and sizes, only the pages
in view are drawn, at the width shown and into the cache, a jump and a zoom
draw what they show, the reading modes change the picture without drawing
again, SEARCH finds the page, the cache is held to its cap, a file that is
not a PDF and a renderer that is missing are said in the window."""

import glob
import os
import time

RIG = {"group": "pdf", "timeout": 240}

TITLE = "Records room"
PAGES = 40
# the page the search word is on, and the landscape one
WORD_PAGE = 25
WIDE_PAGE = 3


def make_pdf(pages):
    """A small valid PDF, written by hand (pdftocairo cannot make one):
    pages is [(width_pt, height_pt, [lines])]. Each page has a red band
    across its top and its lines in black Helvetica on white."""
    objs = [b"<< /Type /Catalog /Pages 2 0 R >>"]
    kids = " ".join("%d 0 R" % (4 + 2 * i) for i in range(len(pages)))
    objs.append(("<< /Type /Pages /Kids [%s] /Count %d >>" % (kids, len(pages))).encode())
    objs.append(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>")
    for i, (w, h, lines) in enumerate(pages):
        ops = ["0.8 0.1 0.1 rg 0 %d %d 40 re f" % (h - 40, w), "0 0 0 rg", "BT /F1 24 Tf 40 %d Td" % (h - 100)]
        for t in lines:
            ops.append("(%s) Tj 0 -32 Td" % t.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)"))
        ops.append("ET")
        stream = "\n".join(ops).encode()
        objs.append(("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %d %d] /Resources << /Font << /F1 3 0 R >> >> "
                     "/Contents %d 0 R >>" % (w, h, 5 + 2 * i)).encode())
        objs.append(b"<< /Length %d >>\nstream\n" % len(stream) + stream + b"\nendstream")
    out = bytearray(b"%PDF-1.4\n")
    offsets = []
    for k, o in enumerate(objs):
        offsets.append(len(out))
        out += b"%d 0 obj\n" % (k + 1) + o + b"\nendobj\n"
    xref = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
    for o in offsets:
        out += b"%010d 00000 n \n" % o
    out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, xref)
    return bytes(out)


def _document(rig, name="test.pdf"):
    pages = [(612, 792, ["Page %d of the test" % (i + 1), "coolant loop"]) for i in range(PAGES)]
    pages[WIDE_PAGE - 1] = (842, 595, ["A landscape page"])
    pages[WORD_PAGE - 1] = (612, 792, ["Page %d" % WORD_PAGE, "uranium glass"])
    d = os.path.join(rig.home, "docs")
    os.makedirs(d, exist_ok=True)
    path = os.path.join(d, name)
    with open(path, "wb") as f:
        f.write(make_pdf(pages))
    return path


def _pictures(rig):
    """The page pictures in the PDF reader's cache, as "page-width" names."""
    root = os.path.join(rig.dir, "cache", "criticality", "pdf")
    return sorted(os.path.basename(p)[:-4] for p in glob.glob(os.path.join(root, "*", "*.png")))


def _idle(rig):
    rig.wait_probe("PdfReader.queue.length === 0 && !PdfReader.workers.some(w => w.running)", True, 30)


def _window_rect(rig):
    found = [w["rect"] for w in rig.windows() if w["title"] == TITLE]
    assert found, "no %r window" % TITLE
    return found[0]


def _page_mean(rig, page):
    """The mean colour of the middle of a page's picture, as drawn on the
    screen."""
    r = rig.probe("PdfReader.pane.paperRect(%d)" % page)
    assert r, "page %d is not in view" % page
    wx, wy = _window_rect(rig)[:2]
    # (below the red band, away from the text)
    x, y, w, h = r
    return rig.image((int(wx + x + w * 0.3), int(wy + y + h * 0.75), int(w * 0.4), int(h * 0.15))).mean()


def check_pdf_draws_pages_in_view_and_modes_by_shader(rig):
    """Opened on a 40-page PDF: 40 pages, the third one landscape; the
    first pages are drawn and not the rest; going to page 30 draws it; a
    zoom draws at a new width; DARK turns the page dark and WHITE ON BLACK
    too, with nothing drawn again; SEARCH finds page 25."""
    mark = rig.mark()
    path = _document(rig)
    rig.ipc("pdf", "open", path)
    try:
        rig.wait_probe("PdfReader.open", True)
        rig.wait_probe("PdfReader.pane !== null", True)
        rig.wait_probe("PdfReader.phase", "ready", 20)
        assert rig.probe("PdfReader.pages") == PAGES
        wide = rig.probe("PdfReader.sizes[%d]" % (WIDE_PAGE - 1))
        assert wide["w"] > wide["h"], wide
        assert rig.probe("PdfReader.title") == "test.pdf"
        rig.wait_probe("PdfReader.renders > 0", True, 30)
        _idle(rig)
        drawn = _pictures(rig)
        pages = sorted({int(n.split("-")[0]) for n in drawn})
        assert 1 in pages, drawn
        # lazily: a few pages about the view, never the whole document
        assert len(pages) <= 8, drawn
        assert max(pages) < 12, drawn
        # at the width it is shown at (in steps of 128 px), no wider
        shown = rig.probe("Math.round(PdfReader.sizes[0].w * PdfReader.pane.ppt)")
        width = int(drawn[0].split("-")[1])
        assert shown <= width < shown + 128 + 1, (shown, drawn)

        rig.probe("PdfReader.pane.go(30)")
        rig.wait_probe("PdfReader.pane.current", 30)
        rig.wait_for(lambda: any(n.startswith("30-") for n in _pictures(rig)), 30, what="page 30 drawn")
        _idle(rig)

        widest = max(int(n.split("-")[1]) for n in _pictures(rig) if n.startswith("30-"))
        rig.probe("PdfReader.pane.zoom(1.5)")
        rig.wait_probe("PdfReader.pane.fit", "free")
        rig.wait_for(lambda: any(n.startswith("30-") and int(n.split("-")[1]) > widest for n in _pictures(rig)), 30,
                     what="page 30 drawn wider")
        _idle(rig)
        # (the whole page in view, for its picture)
        rig.probe("PdfReader.pane.fitTo('page')")
        rig.wait_probe("PdfReader.pane.fit", "page")
        rig.wait_probe("PdfReader.pane.current", 30)
        _idle(rig)
        rig.wait_probe("PdfReader.pane.paperRect(30).length", 4)
        rig.wait_for(lambda: rig.probe("PdfReader.pane.paperRect(30)")[1] >= 0, 10, what="page 30 on view")
        time.sleep(0.5)

        normal = _page_mean(rig, 30)
        assert min(normal) > 200, "a white page shows as %r" % (normal,)
        renders = rig.probe("PdfReader.renders")
        rig.probe("PdfReader.mode = 'dark'")
        rig.wait_for(lambda: max(_page_mean(rig, 30)) < 90, 10, what="the page dark")
        rig.probe("PdfReader.mode = 'sepia'")
        rig.wait_for(lambda: (lambda m: m[0] > m[2] + 20)(_page_mean(rig, 30)), 10, what="the page sepia")
        rig.probe("PdfReader.mode = 'white'")
        rig.wait_for(lambda: max(_page_mean(rig, 30)) < 20, 10, what="the page white on black")
        assert rig.probe("PdfReader.renders") == renders, "a mode drew the pages again"
        rig.probe("PdfReader.mode = 'normal'")

        rig.probe("PdfReader.search('URANIUM')")
        rig.wait_probe("PdfReader.hits.length", 1, 20)
        assert rig.probe("PdfReader.hits[0].page") == WORD_PAGE
        assert "uranium" in rig.probe("PdfReader.hits[0].line")
        rig.probe("PdfReader.pane.nextHit(1)")
        rig.wait_probe("PdfReader.pane.current", WORD_PAGE)
        rig.probe("PdfReader.search('')")
        # the open line (Ctrl+O) given the same document again goes away
        rig.probe("PdfReader.pane.asking = true")
        rig.wait_probe("PdfReader.pane.asking", True)
        rig.probe("PdfReader.load(%s)" % repr(path))
        rig.wait_probe("PdfReader.phase", "ready", 20)
        rig.wait_probe("PdfReader.pane.asking", False)
    finally:
        rig.probe("PdfReader.mode = 'normal'")
        rig.ipc("pdf", "close")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_pdf_cache_is_held_to_its_cap(rig):
    """Shut, the PDF reader's cache keeps no more than its cap of pictures,
    the newest."""
    rig.probe("PdfReader.cacheCap = 3")
    try:
        rig.ipc("pdf", "open", "")
        rig.wait_probe("PdfReader.open", True)
        rig.ipc("pdf", "close")
        rig.wait_for(lambda: len(_pictures(rig)) <= 3, 10, what="the cache pruned to 3")
    finally:
        rig.probe("PdfReader.cacheCap = 600")


def _slow_pdf(pages=3, depth=40):
    """A PDF whose pages each draw a form that draws the next twice, forty
    deep: valid, and more work than pdftocairo ends in its time limit."""
    objs = [b"<< /Type /Catalog /Pages 2 0 R >>"]
    first = 3 + 2 * pages
    kids = " ".join("%d 0 R" % (3 + 2 * i) for i in range(pages))
    objs.append(("<< /Type /Pages /Kids [%s] /Count %d >>" % (kids, pages)).encode())
    for i in range(pages):
        objs.append(("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /XObject << /X %d 0 R >> >> "
                     "/Contents %d 0 R >>" % (first, 4 + 2 * i)).encode())
        objs.append(b"<< /Length 5 >>\nstream\n/X Do\nendstream")
    for k in range(depth):
        me = first + k
        last = k == depth - 1
        c = b"0 0 100 100 re f" if last else b"/X Do /X Do"
        res = b"" if last else b"/Resources << /XObject << /X %d 0 R >> >>" % (me + 1)
        objs.append(b"<< /Type /XObject /Subtype /Form /BBox [0 0 612 792] " + res + b" /Length %d >>\nstream\n" % len(c) + c + b"\nendstream")
    out = bytearray(b"%PDF-1.4\n")
    offsets = []
    for k, o in enumerate(objs):
        offsets.append(len(out))
        out += b"%d 0 obj\n" % (k + 1) + o + b"\nendobj\n"
    xref = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
    for o in offsets:
        out += b"%010d 00000 n \n" % o
    out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, xref)
    return bytes(out)


def _drawing(rig):
    """The pdftocairo processes of this rig's shell."""
    import rig as rigmod
    out = []
    for pid in rigmod.pids_of(rig.run_dir):
        try:
            with open("/proc/%d/cmdline" % pid, "rb") as f:
                argv = f.read().split(b"\0")
        except OSError:
            continue
        if os.path.basename(argv[0]) == b"pdftocairo":
            out.append(pid)
    return out


def check_pdf_holds_a_hostile_document_to_its_bounds(rig):
    """A hair-thin page is drawn, inside the cap on a picture's area (left
    to pdftocairo its height came to twice the cap, and a thinner page
    failed); a page that takes for ever to draw is stopped when another
    document is opened and when the window shuts (it ran to its 30 s limit
    and the next document drew nothing meanwhile); and a long document read
    through keeps its pictures to the cap while it is open."""
    d = os.path.join(rig.home, "docs")
    os.makedirs(d, exist_ok=True)
    thin = os.path.join(d, "thin.pdf")
    with open(thin, "wb") as f:
        f.write(make_pdf([(100, 1800, ["thin"])]))
    slow = os.path.join(d, "slow.pdf")
    with open(slow, "wb") as f:
        f.write(_slow_pdf())
    cap = rig.probe("PdfReader.areaCap")
    try:
        rig.ipc("pdf", "open", thin)
        rig.wait_probe("PdfReader.phase", "ready", 20)
        rig.wait_for(lambda: rig.probe("Object.keys(PdfReader.done).length + Object.keys(PdfReader.failed).length") > 0, 30,
                     what="the thin page drawn or given up")
        assert rig.probe("Object.keys(PdfReader.failed)") == [], "the thin page could not be drawn"
        folder = rig.probe("PdfReader.docDir")
        for png in glob.glob(os.path.join(folder, "*.png")):
            with open(png, "rb") as f:
                head = f.read(24)
            w, h = int.from_bytes(head[16:20], "big"), int.from_bytes(head[20:24], "big")
            assert w * h <= cap, "%s is %d x %d, over the cap of %d px" % (os.path.basename(png), w, h, cap)
        assert oct(os.stat(folder).st_mode & 0o777) == "0o700", oct(os.stat(folder).st_mode)

        rig.ipc("pdf", "open", slow)
        rig.wait_probe("PdfReader.phase", "ready", 20)
        rig.wait_for(lambda: len(_drawing(rig)) > 0, 15, what="the slow pages being drawn")
        old = set(_drawing(rig))
        rig.ipc("pdf", "open", _document(rig, "after.pdf"))
        rig.wait_for(lambda: not old & set(_drawing(rig)), 5, what="the slow document's drawing stopped for the next one")
        rig.wait_for(lambda: rig.probe("PdfReader.title === 'after.pdf' && Object.keys(PdfReader.done).length > 0") is True, 10,
                     what="the next document drawn at once")
        rig.ipc("pdf", "open", slow)
        rig.wait_probe("PdfReader.phase", "ready", 20)
        rig.wait_for(lambda: len(_drawing(rig)) > 0, 15, what="the slow pages being drawn again")
        rig.ipc("pdf", "close")
        rig.wait_for(lambda: _drawing(rig) == [], 5, what="no page still being drawn with the window shut")

        rig.probe("(() => { PdfReader.cacheCap = 3; PdfReader.trimEvery = 2; return true; })()")
        rig.ipc("pdf", "open", _document(rig, "long.pdf"))
        rig.wait_probe("PdfReader.pane !== null && PdfReader.phase === 'ready'", True, 20)
        for page in (10, 20, 30, 40):
            rig.probe("PdfReader.pane.go(%d)" % page)
            rig.wait_for(lambda: any(n.startswith("%d-" % page) for n in _pictures(rig)), 30, what="page %d drawn" % page)
            _idle(rig)
        rig.wait_for(lambda: not rig.probe("PdfReader.open") or len(_pictures(rig)) <= 3 + 8, 10,
                     what="the cache held to its cap while open, not %d pictures" % len(_pictures(rig)))
        # (and the page in view is still shown: its picture was the newest)
        assert rig.probe("PdfReader.open") is True
    finally:
        rig.probe("(() => { PdfReader.cacheCap = 600; PdfReader.trimEvery = 100; return true; })()")
        rig.ipc("pdf", "close")


def check_pdf_says_what_it_cannot_read(rig):
    """A file that is not a PDF, one named like an option, and one that is
    missing each say so in the window; with pdfinfo missing, the window
    says poppler is not installed."""
    mark = rig.mark()
    d = os.path.join(rig.home, "docs")
    os.makedirs(d, exist_ok=True)
    junk = os.path.join(d, "-v.pdf")
    with open(junk, "w") as f:
        f.write("not a pdf at all\n")
    shim = os.path.join(rig.bin_dir, "pdfinfo")
    try:
        # (by a relative name: made absolute, it can never read as an option)
        rig.ipc("pdf", "open", "docs/-v.pdf")
        rig.wait_probe("PdfReader.phase", "error", 20)
        assert rig.probe("PdfReader.path") == junk
        assert rig.probe("PdfReader.error").startswith("NOT A READABLE PDF"), rig.probe("PdfReader.error")
        rig.wait_for(lambda: rig.spot("text", "THIS DOCUMENT CANNOT BE SHOWN", top="PdfReader.pane"), 10, what="the error shown")

        rig.ipc("pdf", "open", os.path.join(d, "nothing-here.pdf"))
        rig.wait_probe("PdfReader.error", "NO SUCH FILE", 20)

        # a pdfinfo that is not there to run (found, but its program gone:
        # what a shell finds as poppler is taken away under it)
        with open(shim, "w") as f:
            f.write("#!/bin/sh\nexit 127\n")
        os.chmod(shim, 0o755)
        rig.ipc("pdf", "open", _document(rig, "again.pdf"))
        rig.wait_probe("PdfReader.toolsMissing", True, 20)
        rig.wait_for(lambda: rig.spot("text", "POPPLER IS NOT INSTALLED", top="PdfReader.pane"), 10, what="the missing tools said")
    finally:
        if os.path.exists(shim):
            os.remove(shim)
        rig.ipc("pdf", "close")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_pdf_zoom_keeps_what_you_look_at(rig):
    """A pinch zooms the pages about the pointer and never magnifies the
    window (it did both, going in), and OTHER FILE asks the file picker
    for another document, in the folder of the one that is open.
    (sway's pointer has no pinch: its handler is given each step.)"""
    mark = rig.mark()
    path = _document(rig)
    other = _document(rig, "other.pdf")
    win = "Windows.keeper('pdf').window"
    pane = "PdfReader.pane"
    rig.ipc("pdf", "open", path)
    try:
        rig.wait_probe("PdfReader.phase", "ready", 20)
        rig.wait_probe(win + "?.pinch?.enabled ?? null", False)
        rig.probe(pane + ".fitTo('width')")
        rig.probe(pane + ".go(12)")
        rig.wait_probe(pane + ".current", 12)
        rig.settle(0.5)
        # a place on page 12, by its share of the page's picture
        rig.probe("root.find(PdfReader.pane, 'objectName', 'pdfPages').contentY += 200")
        rig.settle(0.3)

        def under(at):
            x, y, w, h = rig.probe(pane + ".paperRect(12)")
            return (at[0] - x) / w, (at[1] - y) / h

        # (paperRect's places are the window's own, and so are these)
        x, y, w, h = rig.probe("(v => [v.mapToItem(null, 0, 0).x, v.mapToItem(null, 0, 0).y, v.width, v.height])(root.find(PdfReader.pane, 'objectName', 'pdfPages'))")
        for spot in ((0.5, 0.5), (0.3, 0.3)):
            at = (x + w * spot[0], y + h * spot[1])
            for by in (1.3, 1.2, 1 / 1.3):
                was, ppt = under(at), rig.probe(pane + ".ppt")
                rig.probe("%s.zoom(%s, Qt.point(%s, %s))" % (pane, by, w * spot[0], h * spot[1]))
                rig.settle(0.3)
                now = under(at)
                assert abs(rig.probe(pane + ".ppt") / ppt - by) < 0.01
                assert abs(now[0] - was[0]) < 0.02 and abs(now[1] - was[1]) < 0.02, (spot, by, was, now)
        ppt = rig.probe(pane + ".ppt")
        rig.probe(pane + ".pinch.zoomed(1.25, Qt.point(300, 300))")
        assert abs(rig.probe(pane + ".ppt") / ppt - 1.25) < 0.01
        assert rig.probe(win + ".lens.power") == 1
        rig.probe("root.find(PdfReader.pane, 'objectName', 'pdfOther').clicked()")
        rig.wait_probe("FilePicker.requests.length", 1)
        assert rig.probe("FilePicker.requests[0].folder") == os.path.dirname(path)
        rig.probe("FilePicker.requests[0].take([%s], false, [])" % repr(other))
        rig.wait_probe("[PdfReader.title, PdfReader.phase]", ["other.pdf", "ready"], 20)
    finally:
        rig.ipc("pdf", "close")
    assert not rig.log_errors(since=mark), rig.log_errors(since=mark)


def check_pdf_keys_come_back_to_the_pages(rig):
    """From the header's search line the keys go back to the pages, which
    they turn, by Escape or by a press on a page (there was no way back
    but Enter in the page field), and what was searched for stays marked."""
    import subprocess
    from rig import tool
    mark = rig.mark()
    path = _document(rig)
    pane = "PdfReader.pane"
    search = "root.find(%s, 'objectName', 'pdfSearch')" % pane
    rig.ipc("pdf", "open", path)
    # (a keyboard that stays: wtype's goes as it ends, and nothing in the
    # window has the keys then)
    held = subprocess.Popen([tool("wtype"), "-s", "110000"], env=rig.env(), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        rig.wait_probe("PdfReader.phase", "ready", 20)
        rig.probe(pane + ".fitTo('width')")
        rig.wait_probe(pane + ".current", 1)
        rig.settle(0.5)

        def into_search():
            wx, wy = _window_rect(rig)[:2]
            x, y = rig.probe("root.spot(%s)" % search)
            rig.click(round(wx + x), round(wy + y))
            rig.wait_probe(search + ".activeFocus", True, 5)

        into_search()
        rig.type("uranium")
        rig.wait_for(lambda: rig.probe("PdfReader.hits.length") > 0, 20, what="the word found")
        rig.key_until("Escape", lambda: rig.probe(search + ".activeFocus") is False, what="the keys out of the search line")
        assert rig.probe("PdfReader.hits.length") > 0 and rig.probe(search + ".text") == "uranium"
        rig.key_until("End", lambda: rig.probe(pane + ".current") == PAGES, what="the last page, by the pages' key")
        # and by a press on a page
        into_search()
        wx, wy, ww, wh = _window_rect(rig)
        rig.click(round(wx + ww / 2), round(wy + wh * 0.7))
        rig.wait_probe(search + ".activeFocus", False, 5)
        rig.key_until("Home", lambda: rig.probe(pane + ".current") == 1, what="the first page, by the pages' key")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        held.terminate()
        held.wait()
        rig.move(5, 5)
        rig.ipc("pdf", "close")
