# tools/rig/checks/check_spreadsheet.py
"""HEAT BALANCE, the spreadsheet: formulas come to what they should and
follow their cells, through rows put in, a copy, a fill and undo; cells
that read each other, long chains and heavy formulas neither hang nor
crash the shell; typing, picking and the clipboard work from the keyboard
and the mouse; and a CSV file is written back as it was but for the cell
that was changed, and never over one that could not be read or that
another program changed."""

import json
import os
import time

PUMPS = "pump,flow,on\nP1,10,TRUE\nP2,20,FALSE\nP3,30,TRUE\n"
RIG = {"group": "spreadsheet", "files": {"home/heat/pumps.csv": PUMPS, "home/heat/other.csv": "a,b\n1,2\n"}}

S = "Spreadsheet.sheet"
PANE = "Spreadsheet.pane"


def _path(rig, name="pumps.csv"):
    return os.path.join(rig.home, "heat", name)


def _write(rig, name, data):
    with open(_path(rig, name), "wb") as f:
        f.write(data if isinstance(data, bytes) else data.encode())
    return _path(rig, name)


def _read(rig, name="pumps.csv"):
    with open(_path(rig, name), "rb") as f:
        return f.read()


def _named(name):
    return "root.find(%s, 'objectName', '%s')" % (PANE, name)


def _status(rig):
    return rig.probe(_named("spreadsheetStatus") + ".text")


def _open(rig, name="pumps.csv", data=PUMPS):
    """The window up on a file, read."""
    _write(rig, name, data)
    rig.probe("(%s.open(''), 1)" % S)
    rig.ipc("spreadsheet", "file", _path(rig, name))
    rig.wait_for(lambda: rig.probe(PANE + " !== null"), 10, what="the pane")
    rig.wait_probe("[%s.path, %s.loading]" % (S, S), [_path(rig, name), False])


def _shut(rig):
    rig.probe("(%s.open(''), 1)" % S)
    rig.ipc("spreadsheet", "close")
    rig.wait_for(lambda: rig.probe(PANE + " === null"), 10, what="the window shut")


def _keys(rig):
    """The keyboard on the grid: a click on a cell of the live window."""
    rig.click(*_cell(rig, 0, 0))
    rig.wait_probe(_named("spreadsheetDesk") + ".activeFocus", True, 5)


def _cell(rig, row, column):
    """Where on the screen the middle of a cell is."""
    win = rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == "Heat balance"][0], 10, what="the window")
    at = rig.probe("(g => { const r = g.cellRect(%d, %d); const p = g.mapToItem(null, r.x + r.width / 2, r.y + r.height / 2); return [p.x, p.y]; })(%s)"
                   % (row, column, _named("spreadsheetGrid")))
    return round(win["rect"][0] + at[0]), round(win["rect"][1] + at[1])


def _put(rig, cells):
    rig.probe("(%s.forEach(([r, c, t]) => %s.put(r, c, t)), 1)" % (json.dumps(cells), S))


def _shown(rig, *cells):
    return rig.probe("%s.map(([r, c]) => %s.shown(r, c))" % (json.dumps(cells), S))


# with 1 2 rod / 3 4 "pump a" / 5 _ "pump b" / 1,234.50 50% TRUE in A1:C4
FORMULAS = {
    "=1+2*3": "7", "=-2^2": "4", "=2^3^2": "64", "=(1+2)*3": "9", "=0.1+0.2": "0.3", "=10%": "0.1", "=1/0": "#DIV/0!",
    "=A1+C1": "#VALUE!", "=SUM(A1:B3)": "15", "=sum(a1:a4)": "1243.5", "=SUM(A:A)": "1243.5", "=SUM(A1:A3;1)": "10",
    "=AVERAGE(A1:A3)": "3", '=MIN(A1:B3)&"-"&MAX(A1:B3)': "1-5", "=COUNT(A1:C4)": "7", "=COUNTA(A1:C4)": "11",
    "=COUNTBLANK(A1:C4)": "1", "=MEDIAN(1,2,3,4)": "2.5", "=STDEV(A1:A3)": "2", "=PRODUCT(A1:A3)": "15",
    "=ROUND(1.005,2)": "1.01", "=ROUND(-2.5)": "-3", "=ROUNDUP(1.21,1)": "1.3", "=ROUNDDOWN(-1.29,1)": "-1.2",
    "=INT(-1.5)": "-2", "=MOD(-1,3)": "2", "=LOG10(100)": "2", "=SQRT(-1)": "#NUM!",
    '=IF(A1>0,"yes","no")': "yes", "=IF(A1=0,1,)": "0", '=IFERROR(1/0,"none")': "none", "=AND(TRUE,A1=1)": "TRUE",
    '=SUMIF(C1:C3,"pump*",A1:A3)': "8", '=COUNTIF(A1:A4,">2")': "3", '=AVERAGEIF(A1:A3,">=3")': "4",
    '=COUNTIF(C1:C3,"<>rod")': "2", "=VLOOKUP(3,A1:C3,3,FALSE)": "pump a", "=VLOOKUP(4,A1:C3,2)": "4",
    "=VLOOKUP(9,A1:C3,1,0)": "#N/A", "=MATCH(5,A1:A3,0)": "3", "=INDEX(A1:C3,2,3)": "pump a",
    '=LEN("a""b")': "3", "=UPPER(C1)&LEFT(C2,4)&RIGHT(C2)&MID(C2,2,2)": "RODpumpaum", '=C1="ROD"': "TRUE",
    "=B3=0": "TRUE", "=B3": "0", "=A:A": "#VALUE!", "=NOPE(1)": "#NAME?", "=foo": "#NAME?", "=1+": "#SYNTAX!",
    '="x': "#SYNTAX!", "=ZZZ1": "#REF!", "=J10": "#CYCLE!",
}
# long ones, made in the shell (so long a message to it can get lost)
LONG = {"'=' + '('.repeat(3000)": "#LIMIT!", "'=' + '1+'.repeat(4000) + '1'": "4001", "'=' + '-'.repeat(6000) + '1'": "1",
        "'=' + '1'.repeat(9000)": "#LIMIT!"}


def check_formulas_come_to_what_they_should(rig):
    rig.probe("(%s.open(''), 1)" % S)
    _put(rig, [[0, 0, "1"], [0, 1, "2"], [0, 2, "rod"], [1, 0, "3"], [1, 1, "4"], [1, 2, "pump a"], [2, 0, "5"], [2, 2, "pump b"],
               [3, 0, "1,234.50"], [3, 1, "50%"], [3, 2, "TRUE"]])
    wrong = {}
    for texts, wants in ((json.dumps(list(FORMULAS)), FORMULAS), ("[%s]" % ", ".join(LONG), LONG)):
        got, ms = rig.probe("(from => [%s.map(t => { %s.put(9, 9, t); return %s.shown(9, 9); }), Date.now() - from])(Date.now())" % (texts, S, S))
        wrong.update({t: (g, w) for (t, w), g in zip(wants.items(), got) if g != w})
        assert ms < 1000, "%d ms to work out %d formulas" % (ms, len(wants))
    assert not wrong, wrong
    # a literal stays as typed; ' keeps a formula as text, and is a letter elsewhere
    _put(rig, [[5, 0, "007"], [5, 1, "'=1"], [5, 2, "'tis"]])
    assert _shown(rig, [3, 0], [5, 0], [5, 1], [5, 2]) == ["1,234.50", "007", "=1", "'tis"]
    rig.probe("(%s.open(''), 1)" % S)


def check_formulas_follow_their_cells(rig):
    raw = lambda *cells: rig.probe("%s.map(([r, c]) => %s.raw(r, c))" % (json.dumps(cells), S))  # noqa: E731
    do = lambda what: rig.probe("(%s.%s, 1)" % (S, what))  # noqa: E731
    do("open('')")
    _put(rig, [[0, 0, "1"], [1, 0, "3"], [0, 4, "=A1*2"], [1, 4, "=E1+1"], [2, 4, "=SUM(E1:E2)"]])
    assert _shown(rig, [0, 4], [1, 4], [2, 4]) == ["2", "3", "5"]
    _put(rig, [[0, 0, "10"]])
    assert _shown(rig, [0, 4], [1, 4], [2, 4]) == ["20", "21", "41"], "a change did not reach what reads the cell"
    do("undo()")
    assert _shown(rig, [2, 4]) == ["5"]
    # rows put in and taken out, and that undone
    do("insertRows(1, 2)")
    assert raw([3, 4], [4, 4]) == ["=E1+1", "=SUM(E1:E4)"] and _shown(rig, [4, 4]) == ["5"]
    do("removeRows(0, 1)")
    assert raw([2, 4], [3, 4]) == ["=#REF!+1", "=SUM(E1:E3)"] and _shown(rig, [2, 4]) == ["#REF!"]
    do("undo()")
    do("undo()")
    assert raw([0, 0], [1, 0], [1, 4], [2, 4]) == ["1", "3", "=E1+1", "=SUM(E1:E2)"] and _shown(rig, [2, 4]) == ["5"]
    do("insertColumns(0, 1)")
    assert raw([2, 5]) == ["=SUM(F1:F2)"]
    do("undo()")
    # a fill moves what is not held
    _put(rig, [[0, 7, "=$A$1+A$1+$A1"]])
    do("fill(0, 7, 1, 8, true)")
    do("fill(0, 7, 1, 8, false)")
    assert raw([1, 8]) == ["=$A$1+B$1+$A2"]
    do("open('')")


def check_a_hard_sheet_does_not_hold_the_shell(rig):
    """Cells that read each other are said to; a chain of 100,000 is worked
    out (it would have broken a stack), while the shell answers."""
    rig.probe("(%s.open(''), 1)" % S)
    _put(rig, [[0, 0, "=B1"], [0, 1, "=A1+1"], [0, 2, "=A1"]])
    assert _shown(rig, [0, 0], [0, 1], [0, 2]) == ["#CYCLE!"] * 3
    _put(rig, [[0, 1, "5"]])
    assert _shown(rig, [0, 2]) == ["5"], "a cycle undone is still one"
    rig.probe("(%s.open(''), %s.put(0, 0, '1'), %s.put(1, 0, '=A1+1'), %s.reach(100000, 0), %s.fill(1, 0, 100000, 0, true), %s.shown(100000, 0), 1)" % ((S,) * 6))
    rig.wait_probe(S + ".shown(100000, 0)", "100001", 20)
    # one that would read 40 million cells is stopped
    start = time.time()
    rig.probe("(%s.put(0, 1, '=' + 'SUM(A1:A100001)+'.repeat(400) + '1'), %s.shown(0, 1), 1)" % (S, S))
    rig.wait_probe(S + ".shown(0, 1)", "#LIMIT!", 10)
    assert time.time() - start < 8, "the shell was held up"
    # text that doubles with each cell is stopped too
    rig.probe("(%s.open(''), %s.put(0, 0, 'x'), %s.put(1, 0, '=A1&A1'), %s.fill(1, 0, 60, 0, true), %s.shown(60, 0), 1)" % ((S,) * 5))
    rig.wait_probe(S + ".shown(60, 0)", "#LIMIT!", 10)
    rig.probe("(%s.open(''), 1)" % S)


def check_a_file_is_written_as_it_was(rig):
    """Only the cell changed is another: separator, line ends, encoding,
    blank fields and quotes that are needed stay."""
    mark = rig.mark()
    before = b'name;flow;\r\n1;"\xe9;x";\r\n2;"q""r";\r\n'
    try:
        _open(rig, "semi.csv", before)
        assert rig.probe("[%s.separator, %s.raw(1, 1), %s.raw(2, 1)]" % (S, S, S)) == [";", "é;x", 'q"r']
        assert _status(rig).endswith("ON FILE")
        _put(rig, [[2, 0, "=1+1"]])
        rig.wait_for(lambda: _status(rig).endswith("UNSAVED"), 5, what="UNSAVED on the header")
        assert _read(rig, "semi.csv") == before, "the file was written without SAVE"
        rig.probe("(Spreadsheet.save(), 1)")
        rig.wait_probe(S + ".dirty", False, 5)
        assert _read(rig, "semi.csv") == before.replace(b"\r\n2;", b"\r\n=1+1;"), _read(rig, "semi.csv")
        # undone, it is another than the file's again; done again, it is not
        rig.probe("(%s.undo(), 1)" % S)
        assert rig.probe(S + ".dirty") is True
        rig.probe("(%s.redo(), 1)" % S)
        assert rig.probe(S + ".dirty") is False
        # a new file: to be read by whoever may read others made here
        rig.probe("(%s.saveAs(%s), 1)" % (S, json.dumps(_path(rig, "made.tsv"))))
        assert _read(rig, "made.tsv").startswith(b"name\tflow\t\r\n") and os.stat(_path(rig, "made.tsv")).st_mode & 0o600 == 0o600
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_a_file_is_not_written_over_unasked(rig):
    """Unsaved changes stay through the window shut and another file asked
    for; a file changed elsewhere is read again, or with changes here takes
    a second SAVE; one that could not be read is never written."""
    try:
        _open(rig)
        _put(rig, [[1, 1, "11"]])
        rig.ipc("spreadsheet", "file", _path(rig, "other.csv"))
        rig.wait_probe("Spreadsheet.refused", _path(rig, "other.csv"))
        assert rig.probe(S + ".path") == _path(rig)
        rig.wait_for(lambda: "SAVE OR REVERT" in _status(rig), 5, what="the header saying why")
        rig.ipc("spreadsheet", "close")
        rig.wait_for(lambda: rig.probe(PANE + " === null"), 10, what="the window shut")
        rig.ipc("spreadsheet", "open")
        rig.wait_for(lambda: rig.probe(PANE + " !== null"), 10, what="the pane again")
        assert rig.probe("[%s.raw(1, 1), %s.dirty]" % (S, S)) == ["11", True]
        # changed by another program
        theirs = PUMPS + "P4,40,TRUE\n"
        _write(rig, "pumps.csv", theirs)
        rig.wait_probe(S + ".outside", True, 5)
        assert rig.probe(S + ".save()") is False and _read(rig) == theirs.encode()
        rig.wait_for(lambda: "SAVE AGAIN" in _status(rig), 5, what="the header asking")
        rig.probe("(%s.revert(), 1)" % S)
        rig.wait_probe("[%s.raw(4, 0), %s.raw(1, 1), %s.dirty]" % (S, S, S), ["P4", "10", False], 5)
        assert rig.probe("Spreadsheet.refused") == ""
        # with nothing of one's own it is simply read again
        _write(rig, "pumps.csv", PUMPS.replace("P1", "P9"))
        rig.wait_probe(S + ".raw(1, 0)", "P9", 5)
        # an Excel file, a pipe
        packed = _write(rig, "plant.xlsx", b"PK\x03\x04 and so on")
        pipe = _path(rig, "pipe.csv")
        if not os.path.exists(pipe):
            os.mkfifo(pipe)
        for path, why in ((packed, "Excel"), (pipe, "not a file")):
            rig.ipc("spreadsheet", "file", path)
            rig.wait_probe("[%s.path, %s.loading, %s.locked]" % (S, S, S), [path, False, True], 5)
            assert why in rig.probe(S + ".fault"), rig.probe(S + ".fault")
            assert rig.probe("[%s.put(0, 0, 'x'), %s.save()]" % (S, S)) == [False, False]
        assert _read(rig, "plant.xlsx") == b"PK\x03\x04 and so on"
    finally:
        _shut(rig)


def check_typing_in_the_grid(rig):
    """The keyboard and the mouse: a value typed and taken, a formula with
    its cells clicked, Escape, copy and paste, undo, and Ctrl+S."""
    mark = rig.mark()
    try:
        _open(rig)
        _keys(rig)
        rig.click(*_cell(rig, 1, 3))
        rig.wait_probe("[%s.row, %s.column]" % (PANE, PANE), [1, 3], 5)
        # typed over, Enter down
        rig.type("42")
        rig.wait_probe("[%s.editing, %s.draft]" % (PANE, PANE), [True, "42"], 5)
        rig.key("Return")
        rig.wait_probe("[%s.raw(1, 3), %s.row, %s.editing]" % (S, PANE, PANE), ["42", 2, False], 5)
        # a formula, its cell written by a click
        rig.type("=")
        rig.wait_probe(PANE + ".editing", True, 5)
        rig.click(*_cell(rig, 1, 1))
        rig.wait_probe(PANE + ".draft", "=B2", 5)
        rig.type("*2")
        rig.key("Return")
        rig.wait_probe("[%s.raw(2, 3), %s.shown(2, 3)]" % (S, S), ["=B2*2", "20"], 5)
        # a range by a drag
        rig.type("=SUM(")
        rig.wait_probe(PANE + ".draft", "=SUM(", 5)
        rig.drag(_cell(rig, 1, 1), _cell(rig, 3, 1))
        rig.wait_probe(PANE + ".draft", "=SUM(B2:B4", 5)
        rig.type(")")
        rig.key("Return")
        rig.wait_probe(S + ".shown(3, 3)", "60", 5)
        # given up
        rig.type("no")
        rig.wait_probe(PANE + ".draft", "no", 5)
        rig.key("Escape")
        rig.wait_probe("[%s.editing, %s.raw(4, 3)]" % (PANE, S), [False, ""], 5)
        # the line over the grid has what was typed, the foot what it comes to
        rig.click(*_cell(rig, 2, 3))
        rig.wait_probe(_named("spreadsheetBar") + ".text", "=B2*2", 5)
        rig.drag(_cell(rig, 1, 1), _cell(rig, 3, 1))
        rig.wait_for(lambda: rig.probe(_named("spreadsheetSums") + ".text").upper().startswith("SUM 60"), 5, what="the sum at the foot")
        # copied and pasted: the reference goes along
        rig.click(*_cell(rig, 2, 3))
        rig.wait_probe("[%s.row, %s.column, %s.toRow]" % (PANE, PANE, PANE), [2, 3, 2], 5)
        rig.key("ctrl+c")
        rig.click(*_cell(rig, 3, 4))
        rig.wait_probe("[%s.row, %s.column]" % (PANE, PANE), [3, 4], 5)
        rig.key("ctrl+v")
        rig.wait_probe(S + ".raw(3, 4)", "=C3*2", 5)
        rig.key("ctrl+z")
        rig.wait_probe(S + ".raw(3, 4)", "", 5)
        # Ctrl+S writes it
        rig.key("ctrl+s")
        rig.wait_probe(S + ".dirty", False, 5)
        assert _read(rig) == b"pump,flow,on,\nP1,10,TRUE,42\nP2,20,FALSE,=B2*2\nP3,30,TRUE,=SUM(B2:B4)\n", _read(rig)
        rig.shot("spreadsheet")
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_picking_and_widths_by_the_mouse(rig):
    """The wheel scrolls the grid, a column's edge is dragged wider, a letter
    picks its column, a right click leaves the block picked, and the line
    over the grid is typed in; a cell half typed goes in as the window is
    shut."""
    mark = rig.mark()
    try:
        _open(rig)
        _keys(rig)
        rig.pointer.move(*_cell(rig, 5, 3))
        rig.wheel(5)
        rig.wait_for(lambda: rig.probe(_named("spreadsheetFlick") + ".contentY") > 0, 5, what="the grid scrolled")
        rig.probe("(%s.contentY = 0, 1)" % _named("spreadsheetFlick"))
        x, y = _cell(rig, 0, 1)
        half, high = rig.probe("(g => [g.cellRect(0, 1).width / 2, g.rowHeight])(%s)" % _named("spreadsheetGrid"))
        was = rig.probe(S + ".widthOf(1)")
        rig.drag((round(x + half) - 1, round(y - high)), (round(x + half) + 79, round(y - high)))
        rig.wait_for(lambda: rig.probe(S + ".widthOf(1)") > was + 3, 5, what="the column wider")
        assert rig.probe(S + ".dirty") is False, "a width counted as a change of the file"
        rig.click(_cell(rig, 0, 2)[0], round(y - high))
        rig.wait_probe("[%s.whole, %s.column]" % (PANE, PANE), ["columns", 2], 5)
        rig.drag(_cell(rig, 1, 0), _cell(rig, 2, 1))
        block = "[%s.firstRow, %s.firstColumn, %s.lastRow, %s.lastColumn]" % ((PANE,) * 4)
        rig.wait_probe(block, [1, 0, 2, 1], 5)
        rig.click(*_cell(rig, 2, 1), button="right")
        rig.settle(0.5)
        assert rig.probe(block) == [1, 0, 2, 1], "a right click in the block let it go"
        rig.key("Escape")
        rig.probe("(%s.goTo('B3'), 1)" % PANE)
        rig.wait_probe(block, [2, 1, 2, 1], 5)
        rig.probe("(%s.forceActiveFocus(), 1)" % _named("spreadsheetBar"))
        rig.wait_probe(PANE + ".editing", True, 5)
        rig.key("ctrl+a")
        rig.type("77")
        rig.key("Return")
        rig.wait_probe(S + ".raw(2, 1)", "77", 5)
        rig.type("half")
        rig.wait_probe(PANE + ".draft", "half", 5)
        rig.ipc("spreadsheet", "close")
        rig.wait_for(lambda: rig.probe(PANE + " === null"), 10, what="the window shut")
        rig.wait_probe(S + ".raw(3, 1)", "half", 5)
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _shut(rig)


def check_fuel_handling_opens_a_sheet(rig):
    """Fuel handling's Open with lists the spreadsheet for a CSV file, and
    Enter on it opens the file here; it is not listed for another kind."""
    row = "Heat balance (the shell's spreadsheet)"
    path = _write(rig, "pumps.csv", PUMPS)
    try:
        rig.ipc("files", "open", os.path.dirname(path))
        rig.wait_probe("Files.pane !== null && Files.windowOpen", True, 8)
        win = rig.wait_for(lambda: [w for w in rig.windows() if w["title"] == "Fuel handling"][0], 10, what="the file manager's window")
        # (sway gives a window the keys once it was clicked: a quiet spot)
        rig.settle(1.0)
        rig.click(win["rect"][0] + win["rect"][2] // 2, win["rect"][1] + win["rect"][3] * 3 // 4)
        rig.probe("Files.pane.openWith(%r)" % path)
        rig.wait_for(lambda: rig.spot("text", row, top="Files.pane"), 10, what="the spreadsheet's row")
        rig.type("heat balance")
        rig.wait_for(lambda: rig.probe("root.find(Files.pane, 'text', %r) === null" % "Procedures (the shell's editor)"), 10, what="the list narrowed")
        rig.key("Return")
        rig.wait_probe("[Spreadsheet.windowOpen, %s.path, %s.raw(1, 0)]" % (S, S), [True, path, "P1"], 10)
        other = _write(rig, "plain.txt", "plain\n")
        rig.probe("Files.pane.openWith(%r)" % other)
        rig.wait_for(lambda: rig.spot("text", "OPEN PLAIN.TXT WITH", top="Files.pane"), 10, what="Open with on a text file")
        assert rig.spot("text", row, top="Files.pane") is None, "the spreadsheet is offered for a file that is not one"
    finally:
        rig.ipc("files", "close")
        _shut(rig)
