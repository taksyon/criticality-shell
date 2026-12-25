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
