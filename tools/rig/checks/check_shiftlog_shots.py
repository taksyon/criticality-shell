# tools/rig/checks/check_shiftlog_shots.py
"""The pictures of the shift log's work orders as files
(services/ShiftShots.qml, plugin/src/shotstore.cpp): stored as WebP without
the order changing, a photograph with loss and a screenshot without; moved
into the folder the machines share and shown on the other one, a placeholder
until then; the PNGs from before converted once, a shell killed in the
middle of it losing none; and none thrown away while anything might still
name it. Two machines are two rigs, each with a state directory and a name
of its own, over one folder."""

import json
import os
import random
import struct
import subprocess
import time
import zlib

import check_shiftlog as log
from check_shiftlog_sync import _order
from rig import Rig, tool

RIG = {"group": "shiftlog-shots", "timeout": 300}

PANE = log.PANE
AT = 1797900000000
PICTURES = "ShiftLog.pictures"


def _png(path, w=96, h=64, seed=1, noise=False):
    """A picture of blocks, as a screenshot is, or of noise over a slope,
    as a photograph is; another seed is another picture."""
    r = random.Random(seed)
    raw = bytearray()
    cells = [[bytes(r.randrange(256) for _ in range(3)) for _ in range(w // 8 + 1)] for _ in range(h // 8 + 1)]
    for y in range(h):
        raw.append(0)
        if noise:
            for x in range(w):
                raw += bytes(min(255, max(0, int(40 + 120 * (x + y) / (w + h) + r.gauss(0, 6)))) for _ in range(3))
        else:
            for x in range(w):
                raw += cells[y // 8][x // 8]

    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + _chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                + _chunk(b"IDAT", zlib.compress(bytes(raw), 1)) + _chunk(b"IEND", b""))
    return path


def _bytes(path):
    with open(path, "rb") as f:
        return f.read()


def _chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)


def _deep(path, w=200, h=100):
    """A PNG of 16 bits a colour."""
    raw = b"".join(b"\0" + b"".join(struct.pack(">HHH", x * 300 + y, y * 600 + x, x * y) for x in range(w)) for y in range(h))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + _chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 16, 2, 0, 0, 0))
                + _chunk(b"IDAT", zlib.compress(raw, 1)) + _chunk(b"IEND", b""))


def _animated(path, w=200, h=100):
    """A PNG of two pictures, one after the other."""
    b = _bytes(_png(path, w, h))
    turn = lambda n: _chunk(b"fcTL", struct.pack(">IIIIIHHBB", n, w, h, 0, 0, 1, 10, 0, 0))  # noqa: E731
    second = zlib.compress((b"\0" + bytes(range(200)) * (w * 3 // 200)) * h)
    with open(path, "wb") as f:
        f.write(b[:33] + _chunk(b"acTL", struct.pack(">II", 2, 0)) + turn(0) + b[33:-12]
                + turn(1) + _chunk(b"fdAT", struct.pack(">I", 2) + second) + b[-12:])


def _kind(path):
    """ "lossless" or "lossy" for a whole WebP file, else None"""
    b = _bytes(path)
    if b[:4] != b"RIFF" or b[8:12] != b"WEBP" or struct.unpack("<I", b[4:8])[0] + 8 != len(b):
        return None
    return "lossless" if b"VP8L" in b[12:64] else "lossy"


def _ls(d):
    try:
        return sorted(os.listdir(d))
    except OSError:
        return []


def _off(rig):
    rig.write_config({"shiftlog": {"sync": "", "syncFolder": ""}})
    rig.wait_probe("ShiftLog.syncFolder", "")


def _on(rig, folder):
    rig.write_config({"shiftlog": {"syncFolder": folder}})
    rig.wait_probe("ShiftLog.syncFolder", folder)


def _run(rig):
    """The files gone over, from its start to its end, after whatever was
    under way."""
    for _ in range(2):
        turn = rig.probe(PICTURES + ".turn")
        rig.probe("(p => { p.run(); return 1; })(%s)" % PICTURES)
        rig.wait_probe("%s.turn > %d" % (PICTURES, turn), True, 30)


def _fresh(rig, orders):
    """The log with these orders and no picture known of from before."""
    _off(rig)
    log._fresh(rig, [])
    rig.probe(log.FORGET)
    rig.probe("(p => { p.going = {}; p.mine = []; p.folders = []; p.grace = 30; p.plain = false; return 1; })(%s)" % PICTURES)
    for f in _ls(rig.state_path("shiftlog-shots")):
        os.remove(rig.state_path("shiftlog-shots/" + f))
    rig.write_state("shiftlog.json", {"log": {}, "orders": orders, "scrapped": []})
    rig.wait_probe("ShiftLog.orders.map(o => o.id)", [o["id"] for o in orders])


def _shown(order, name):
    return "(s => s ? [s.shown, root.find(s, 'objectName', 'shotSays')?.text ?? ''] : null)(root.find(root.find(%s, 'objectName', 'card-%s'), 'name', %s))" % (
        PANE, order, json.dumps(name))


def _trash(rig):
    return _ls(os.path.join(rig.dir, "data", "Trash", "files"))


def _named(name):
    """A machine's own name for the scripts that ask (uname -n)."""
    return {"bin/uname": "#!/bin/sh\necho %s\n" % name}


def _machine(name, folder, state=None):
    """A machine: a rig of its own, over `folder`."""
    m = Rig(size=(1400, 900), files=_named(name), config={"shiftlog": {"syncFolder": folder}}, start_shell=False)
    m.start()
    try:
        os.chmod(os.path.join(m.bin_dir, "uname"), 0o755)
        for file, value in (state or {}).items():
            m.write_state(file, value)
        m.start_shell(sync=False)
        m.wait_probe("ShiftLog.loaded && %s.surveyed" % PICTURES, True, 20)
    except BaseException:
        m.stop()
        raise
    return m


def check_a_new_picture_becomes_webp(rig):
    """Put on over IPC and from the darkroom's hand: a WebP a moment later,
    the PNG gone, the order not changed by it, and the card and the call
    have the file it is in now. With no encoder it stays a PNG."""
    mark = rig.mark()
    _fresh(rig, [_order("n1", "the fan", AT)])
    shots = rig.state_path("shiftlog-shots")
    plain = _png(os.path.join(rig.home, "grab.png"), 320, 200)
    photo = _png(os.path.join(rig.home, "photo.png"), 320, 200, noise=True)
    try:
        rig.ipc("shiftlog", "open")
        for n, p in enumerate((plain, photo)):
            assert rig.ipc("shiftlog", "attach", "n1", p) == "attaching to: the fan"
            rig.wait_probe("ShiftLog.orders[0].shots.length", n + 1)
        names = rig.probe("ShiftLog.orders[0].shots")
        changed = rig.probe("ShiftLog.orders[0].changed")
        assert all(n.startswith("shot-") and n.endswith(".png") and len(n.split("-")[3]) == 16 for n in names), names
        want = [n[:-4] + ".webp" for n in names]
        rig.wait_for(lambda: _ls(shots) == sorted(want), 15, what="both as WebP and no PNG: %s" % _ls(shots))
        assert [_kind(os.path.join(shots, w)) for w in want] == ["lossless", "lossy"]
        assert rig.ipc("shiftlog", "shots", "n1").split("\n") == [os.path.join(shots, w) for w in want]
        assert rig.probe("[ShiftLog.orders[0].shots, ShiftLog.orders[0].changed]") == [names, changed]
        for n in names:
            rig.wait_probe(_shown("n1", n), [True, ""])
        # (nothing more to do: a run leaves them as they are)
        was = [os.stat(os.path.join(shots, w)).st_mtime_ns for w in want]
        _run(rig)
        assert [os.stat(os.path.join(shots, w)).st_mtime_ns for w in want] == was

        # a click opens the file it is in by then, though the card was not
        # told (as in a long run, which says so only at its end)
        rect = log._rect(rig)
        moved = [os.path.join(shots, x) for x in (want[0], names[0])]
        os.rename(*moved)
        at = log._still(rig, lambda: rig.spot("name", names[0], top=PANE), "the picture on its card")
        n = len(rig.stub_calls("xdg-open"))
        rig.click(rect[0] + at[0], rect[1] + at[1])
        rig.wait_for(lambda: len(rig.stub_calls("xdg-open")) > n, 5, what="the picture opened")
        assert rig.stub_calls("xdg-open")[-1]["args"] == [moved[1]], rig.stub_calls("xdg-open")[-1]
        os.rename(*reversed(moved))

        # PASTE SHOT, and the darkroom's shot in hand
        with open(plain, "rb") as f:
            subprocess.run([tool("wl-copy"), "--type", "image/png"], stdin=f, env=rig.env(), timeout=5, check=True,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        rig.probe("ShiftLog.pasteShot('n1')")
        rig.wait_probe("ShiftLog.orders[0].shots.length", 3)
        held = rig.probe(PICTURES + ".fresh()")
        _png(held, 320, 200, seed=9)
        rig.probe("ShiftLog.offer(%s)" % json.dumps(os.path.basename(held)))
        _run(rig)
        assert os.path.exists(held), "a shot in hand was taken before it was on an order"
        assert rig.probe("ShiftLog.takeOffered('n1')") is True
        names = rig.probe("ShiftLog.orders[0].shots")
        assert names[3] == os.path.basename(held), names
        want = sorted(n[:-4] + ".webp" for n in names)
        rig.wait_for(lambda: _ls(shots) == want, 15, what="all four as WebP: %s" % _ls(shots))

        rig.probe(PICTURES + ".plain = true")
        rig.ipc("shiftlog", "attach", "n1", plain)
        rig.wait_probe("ShiftLog.orders[0].shots.length", 5)
        last = rig.probe("ShiftLog.orders[0].shots[4]")
        _run(rig)
        assert _bytes(os.path.join(shots, last)) == _bytes(plain)
        rig.wait_probe(_shown("n1", last), [True, ""])
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        rig.probe(PICTURES + ".plain = false")
        log._shut(rig)


def check_what_a_webp_cannot_hold_stays(rig):
    """A PNG of 16 bits a colour and an animated one stay as they are, to
    the byte, and go into the folder so."""
    d = os.path.join(rig.home, "whole")
    os.makedirs(d)
    shots = rig.state_path("shiftlog-shots")
    names = ["shot-20261229-040404-animated.png", "shot-20261229-040404-deep.png", "shot-20261229-040404-plain.png"]
    _fresh(rig, [])
    for n, make in zip(names, (_animated, _deep, _png)):
        make(os.path.join(shots, n))
    was = [_bytes(os.path.join(shots, n)) for n in names]
    rig.write_state("shiftlog.json", {"log": {}, "scrapped": [], "orders": [_order("w1", "the odd ones", AT, shots=names)]})
    rig.wait_probe("ShiftLog.orders.map(o => o.id)", ["w1"])
    _run(rig)
    webp = names[2][:-4] + ".webp"
    assert _ls(shots) == [*names[:2], webp], _ls(shots)
    _on(rig, d)
    try:
        rig.wait_for(lambda: _ls(d + "/shots") == [*names[:2], webp] and _ls(shots) == [], 15, what="all three in the folder")
        assert [_bytes(os.path.join(d, "shots", n)) for n in names[:2]] == was[:2]
    finally:
        _off(rig)


def check_a_lost_archive_is_not_said_to_be_empty(rig):
    """Orders were scrapped and the archive's file has gone (lost, or away to
    be mended): this machine's file in the folder says nothing of the
    archive's pictures, so that no other throws one away for want of a name."""
    d = os.path.join(rig.home, "lost")
    os.makedirs(d)
    name = "shot-20261229-050505-dddddddddddd.png"
    _fresh(rig, [])
    rig.stop_shell()
    rig.write_state("shiftlog.json", {"log": {}, "orders": [], "scrapped": [{"id": "s1", "at": AT}]})
    rig.write_state("shiftlog-archive.json", {"orders": [dict(_order("s1", "scrapped", AT - 5, shots=[name]), gone=AT)]})
    rig.write_config({"shiftlog": {"syncFolder": d}})
    rig.start_shell()
    mine = os.path.join(d, "shiftlog-%s.json" % os.uname().nodename)
    says = lambda: json.loads(_bytes(mine)).get("pictures", "nothing")  # noqa: E731
    try:
        rig.wait_for(lambda: says() == [name], 20, what="the archive's picture said")
        os.remove(rig.state_path("shiftlog-archive.json"))
        _run(rig)
        rig.wait_for(lambda: says() == "nothing", 15, what="nothing said of an archive that has gone")
        # (and where nothing was ever scrapped, none is no loss)
        rig.write_state("shiftlog.json", {"log": {}, "orders": [], "scrapped": []})
        rig.wait_probe("ShiftLog.scrapped.length", 0)
        _run(rig)
        rig.wait_for(lambda: says() == [], 15, what="an archive that never was said to be empty")
    finally:
        _off(rig)


def check_one_not_here_yet_is_drawn_when_it_comes(rig):
    """An order named a picture before the folder had it: its place is kept
    and says so, nothing of the order changes, and it is drawn once it is
    there, with no restart."""
    d = os.path.join(rig.home, "late")
    os.makedirs(d)
    name = "shot-20261229-010203-0123456789ab.png"
    _fresh(rig, [_order("l1", "the pump", AT, shots=[name])])
    _on(rig, d)
    try:
        rig.ipc("shiftlog", "open")
        rig.wait_probe(_shown("l1", name), [False, "NOT HERE YET"], 15)
        assert rig.ipc("shiftlog", "shots", "l1") == "not here yet: " + name
        # (a WebP made by this shell: the bytes another machine's would be)
        made = _png(rig.state_path("shiftlog-shots/x.png"))
        rig.probe("ShiftLog.addOrder('maker', 'low', '', ['x.png'])")
        rig.wait_for(lambda: _ls(d + "/shots") == ["x.webp"], 15, what="a WebP in the folder")
        assert not os.path.exists(made)
        # it comes as Syncthing brings it
        temp = os.path.join(d, "shots", ".syncthing.%s.tmp" % name)
        with open(temp, "wb") as f:
            f.write(_bytes(d + "/shots/x.webp"))
        rig.settle(1)
        assert rig.probe(_shown("l1", name)) == [False, "NOT HERE YET"]
        os.rename(temp, os.path.join(d, "shots", name[:-4] + ".webp"))
        rig.wait_probe(_shown("l1", name), [True, ""], 10)
        assert rig.ipc("shiftlog", "shots", "l1") == os.path.join(d, "shots", name[:-4] + ".webp")
        assert rig.probe("ShiftLog.orders.find(o => o.id === 'l1').changed") == AT
    finally:
        log._shut(rig)
        _off(rig)


def check_pictures_from_before_are_moved_once(rig):
    """The PNGs of open, cleared and archived orders, and what a run cut off
    left: each a WebP in the folder and the PNG gone, one that can't be read
    as a picture as it was, one no order names left alone, and a name another
    picture has in the folder kept here. The next start does nothing."""
    d = os.path.join(rig.home, "before")
    os.makedirs(d + "/shots")
    shots = rig.state_path("shiftlog-shots")
    _fresh(rig, [])
    rig.stop_shell()
    names = ["Screenshot_2026-12-25_10-10-1%d.png" % i for i in range(6)]
    for i, n in enumerate(names):
        _png(os.path.join(shots, n), seed=i)
    with open(os.path.join(shots, "broken.png"), "wb") as f:
        f.write(_bytes(os.path.join(shots, names[0]))[:200])
    broken = _bytes(os.path.join(shots, "broken.png"))
    stray = _bytes(os.path.join(shots, names[5]))
    # another picture by the name the fifth would have
    other = b"RIFF another machine's"
    with open(os.path.join(d, "shots", names[4][:-4] + ".webp"), "wb") as f:
        f.write(other)
    with open(os.path.join(d, ".shiftlog-sync." + names[0][:-4] + ".webp"), "wb") as f:
        f.write(b"RIFF half a")
    rig.write_state("shiftlog.json", {"log": {}, "scrapped": [{"id": "b9", "at": AT}], "orders": [
        _order("b1", "open", AT, shots=[names[0], names[1], "broken.png", names[4]]),
        _order("b2", "cleared", AT, open=False, closed=AT + 1, shots=[names[2]])]})
    rig.write_state("shiftlog-archive.json", {"orders": [dict(_order("b9", "scrapped", AT - 5, shots=[names[3]]), gone=AT)]})
    rig.write_state("shiftlog-shots.json", {})
    rig.write_config({"shiftlog": {"syncFolder": d}})
    rig.start_shell()
    webp = [n[:-4] + ".webp" for n in names]
    # (the one whose WebP name is taken goes under its own)
    want = sorted(webp[:5] + [names[4], "broken.png"])
    rig.wait_for(lambda: _ls(d + "/shots") == want, 20, what="the pictures in the folder: %s" % _ls(d + "/shots"))
    rig.wait_for(lambda: _ls(shots) == [names[5]], what="the ones moved gone from here: %s" % _ls(shots))
    assert [_kind(os.path.join(d, "shots", w)) for w in webp[:4]] == ["lossless"] * 4
    assert _bytes(d + "/shots/" + webp[4]) == other
    assert _bytes(d + "/shots/broken.png") == broken
    assert _bytes(os.path.join(shots, names[5])) == stray
    assert not [f for f in _ls(d) if f.startswith(".")], _ls(d)
    rig.wait_for(lambda: rig.read_state("shiftlog-shots.json").get("mine"), what="the ledger")
    assert sorted(rig.read_state("shiftlog-shots.json")["mine"]) == sorted(set(want) - {webp[4]})
    # the archive says so to the other machines, and its page has it
    mine = os.path.join(d, "shiftlog-%s.json" % os.uname().nodename)
    rig.wait_for(lambda: json.loads(_bytes(mine))["pictures"] == [names[3]], what="the archive's pictures in the folder's file")
    try:
        rig.ipc("shiftlog", "archive")
        rig.wait_probe("(s => s?.shown ?? false)(root.find(root.find(%s, 'objectName', 'archivePage'), 'name', %s))" % (PANE, json.dumps(names[3])), True, 15)
    finally:
        log._shut(rig)
    was = {f: os.stat(os.path.join(d, "shots", f)).st_mtime_ns for f in want}
    rig.restart_shell()
    rig.wait_probe("ShiftLog.loaded && %s.surveyed" % PICTURES, True, 20)
    _run(rig)
    assert {f: os.stat(os.path.join(d, "shots", f)).st_mtime_ns for f in _ls(d + "/shots")} == was
    _off(rig)


def _nices(pid):
    """How far back each of the shell's threads stands."""
    out = set()
    for t in _ls("/proc/%d/task" % pid):
        try:
            with open("/proc/%d/task/%s/stat" % (pid, t)) as f:
                out.add(f.read().rsplit(")", 1)[1].split()[16])
        except OSError:
            pass
    return out


def check_a_shell_killed_on_the_way_loses_none(rig):
    """Killed again and again while it goes through a pile of pictures: each
    is whole in one place or the other every time, and the next starts bring
    them all through."""
    d = os.path.join(rig.home, "killed")
    os.makedirs(d)
    shots = rig.state_path("shiftlog-shots")
    _fresh(rig, [])
    rig.stop_shell()
    names = ["shot-20261201-1010%02d-4242.png" % i for i in range(24)]
    sizes = {}
    for i, n in enumerate(names):
        sizes[n] = len(_bytes(_png(os.path.join(shots, n), 1200, 800, seed=i)))
    rig.write_state("shiftlog.json", {"log": {}, "scrapped": [], "orders": [_order("k1", "the pile", AT, shots=names)]})
    rig.write_state("shiftlog-archive.json", {"orders": []})
    rig.write_state("shiftlog-shots.json", {})
    rig.write_config({"shiftlog": {"syncFolder": d}})

    def whole():
        for n in names:
            png, webp = os.path.join(shots, n), os.path.join(d, "shots", n[:-4] + ".webp")
            here = os.path.exists(png) and len(_bytes(png)) == sizes[n]
            there = os.path.exists(webp) and _kind(webp) == "lossless"
            assert here or there, "%s is in no whole file" % n
            assert there or not os.path.exists(webp), "half a WebP under its name: %s" % n

    cut, nice = 0, set()
    for go in range(3):
        had = len(_ls(d + "/shots"))
        rig.start_shell(wait=False)
        rig.wait_for(lambda: len(_ls(d + "/shots")) >= had + 2 + go, 30, interval=0.01, what="some of them through")
        nice.update(_nices(rig.shell_pid()))
        rig.stop_shell("KILL")
        whole()
        cut += len(_ls(d + "/shots")) < len(names)
    # (behind everything else the machine does)
    assert "15" in nice, "no worker of the shell's steps back: %s" % nice
    assert cut, "it was through before it was killed: the check proves nothing"
    rig.start_shell()
    rig.wait_for(lambda: len(_ls(d + "/shots")) == len(names) and _ls(shots) == [], 60, what="all of them through")
    whole()
    assert not [f for f in _ls(d) if f.startswith(".")], _ls(d)
    _off(rig)


def check_none_goes_while_in_doubt(rig):
    """A picture taken off its order here, with no days to wait: it stays
    while another machine's log or archive names it, does not say what its
    archive holds, can't be read, has gone or is from before that, while this machine's own
    archive can't be read, and when another machine put it there. With all
    of them sure it goes, to the trash."""
    d = os.path.join(rig.home, "doubt")
    os.makedirs(d)
    name, theirs = "shot-20261229-020202-aaaaaaaaaaaa.png", "shot-20261229-020202-bbbbbbbbbbbb.png"
    _fresh(rig, [_order("d1", "the valve", AT, shots=[name, theirs])])
    _png(rig.state_path("shiftlog-shots/" + name))
    os.makedirs(d + "/shots")
    _on(rig, d)
    there = os.path.join(d, "shots", name[:-4] + ".webp")
    rig.wait_for(lambda: os.path.exists(there), 15, what="the picture in the folder")
    not_ours = os.path.join(d, "shots", theirs[:-4] + ".webp")
    with open(not_ours, "wb") as f:
        f.write(_bytes(there))

    def other(state):
        temp = os.path.join(d, ".syncthing.tmp")
        with open(temp, "w") as f:
            f.write(state if isinstance(state, str) else json.dumps(state))
        os.rename(temp, os.path.join(d, "shiftlog-other.json"))

    plain = {"orders": [], "scrapped": [], "pictures": []}
    other(plain)
    rig.probe(PICTURES + ".grace = 0")
    rig.probe("ShiftLog.steps.aside(() => { ShiftLog.removeShot('d1', %s); ShiftLog.removeShot('d1', %s); return 1; })" % (json.dumps(name), json.dumps(theirs)))
    going = lambda: rig.probe(PICTURES + ".going")  # noqa: E731
    rig.probe(PICTURES + ".grace = 30")
    rig.wait_for(lambda: going().get(name, {}).get("at", 0) > 0, 15, what="the picture let go of: %s" % going())
    assert going()[name]["logs"] and os.path.exists(there)
    # (days left)
    _run(rig)
    assert os.path.exists(there)
    rig.probe(PICTURES + ".grace = 0")

    def stays(why, state):
        other(state)
        _run(rig)
        assert os.path.exists(there), "gone though " + why
        assert name in going(), "forgotten though " + why

    # (stopped from going the moment the doubt ends: a run starts by itself
    # when the folder changes)
    old = _order("d1", "the valve", AT - 5, shots=[name])
    stays("an older shell's file says nothing of its archive", {"orders": [], "scrapped": []})
    stays("another machine's log can't be read", '{"orders": [')
    stays("another machine's order names it", dict(plain, orders=[old]))
    stays("another machine's archive names it", dict(plain, pictures=[name]))
    rig.probe(PICTURES + ".grace = 30")
    other(plain)
    rig.wait_for(lambda: going()[name]["at"] > 0, 15, what="counted from now again")
    os.rename(os.path.join(d, "shiftlog-other.json"), os.path.join(rig.home, "aside.json"))
    rig.probe(PICTURES + ".grace = 0")
    _run(rig)
    assert os.path.exists(there), "gone though a machine's log has gone"
    archive = rig.state_path("shiftlog-archive.json")
    with open(archive, "w") as f:
        f.write("{ half")
    os.rename(os.path.join(rig.home, "aside.json"), os.path.join(d, "shiftlog-other.json"))
    _run(rig)
    assert os.path.exists(there), "gone though the archive here can't be read"
    assert _trash(rig) == [], _trash(rig)

    # (the other's file is the one from before: nothing heard of it since)
    os.remove(archive)
    rig.write_state("shiftlog-archive.json", {"orders": []})
    rig.ipc("shiftlog", "retitle", "d1", "the valve, again")
    rig.settle(2.5)
    _run(rig)
    assert os.path.exists(there), "gone though the other machine has not been heard from since"
    other(plain)
    _run(rig)
    rig.wait_for(lambda: not os.path.exists(there), 15, what="the picture gone at last: %s" % going())
    assert _trash(rig) == [os.path.basename(there)], _trash(rig)
    assert os.path.exists(not_ours), "another machine's picture is gone"
    rig.wait_probe(PICTURES + ".going", {})
    assert rig.read_state("shiftlog-shots.json")["mine"] == []
    _off(rig)


def check_a_machine_off_for_weeks_throws_none_away(rig):
    """A picture let go of here, then this machine off for longer than one
    is kept. Another put a change of its own on the order meanwhile, with the
    picture on it, which has not come yet as the shell starts: the picture
    is there when it does."""
    d = os.path.join(rig.home, "weeks")
    os.makedirs(d + "/shots")
    name = "shot-20261229-060606-eeeeeeeeeeee.png"
    theirs = os.path.join(d, "shiftlog-other.json")
    _fresh(rig, [_order("m1", "the valve", AT)])
    with open(theirs, "w") as f:
        json.dump({"orders": [_order("m1", "the valve", AT)], "scrapped": [], "pictures": []}, f)
    _png(rig.state_path("shiftlog-shots/" + name))
    _on(rig, d)
    rig.probe("ShiftLog.steps.aside(() => { ShiftLog.addShot('m1', %s); return 1; })" % json.dumps(name))
    there = os.path.join(d, "shots", name[:-4] + ".webp")
    rig.wait_for(lambda: os.path.exists(there), 15, what="the picture in the folder")
    rig.probe("ShiftLog.steps.aside(() => { ShiftLog.removeShot('m1', %s); return 1; })" % json.dumps(name))
    rig.wait_for(lambda: rig.probe(PICTURES + ".going").get(name, {}).get("at", 0) > 0, 15, what="the picture let go of")
    rig.wait_for(lambda: (rig.read_state("shiftlog-shots.json") or {}).get("going", {}).get(name, {}).get("at", 0) > 0, what="written down")
    rig.stop_shell()
    # all of it forty days ago
    ledger, ago = rig.read_state("shiftlog-shots.json"), 40 * 86400
    ledger["going"][name]["at"] -= ago * 1000
    rig.write_state("shiftlog-shots.json", ledger)
    for f in _ls(d):
        if f.endswith(".json"):
            os.utime(os.path.join(d, f), (time.time() - ago - 60,) * 2)
    rig.start_shell()
    try:
        rig.wait_probe("ShiftLog.loaded && %s.surveyed" % PICTURES, True, 20)
        _run(rig)
        assert os.path.exists(there), "gone before the other machine was heard from"
        temp = os.path.join(d, ".syncthing.tmp")
        with open(temp, "w") as f:
            json.dump({"orders": [_order("m1", "their valve", AT * 2, shots=[name])], "scrapped": [], "pictures": []}, f)
        os.rename(temp, theirs)
        rig.wait_probe("ShiftLog.orders.map(o => o.shots)", [[name]], 15)
        _run(rig)
        assert _kind(there) == "lossless"
        rig.wait_probe(PICTURES + ".going", {})
    finally:
        _off(rig)


def check_a_folder_not_there_or_turned_off(rig):
    """The folder is not there yet: the picture waits here and is shown, and
    goes in once it is. With the folder turned off its pictures are copied
    back, and the folder's stay."""
    d = os.path.join(rig.home, "gone")
    name = "shot-20261229-030303-cccccccccccc.png"
    _fresh(rig, [_order("g1", "the gauge", AT, shots=[name])])
    own = _png(rig.state_path("shiftlog-shots/" + name))
    _on(rig, d)
    _run(rig)
    assert not os.path.exists(d), "the folder was made"
    assert os.path.exists(own) and rig.ipc("shiftlog", "shots", "g1") == own
    os.makedirs(d)
    rig.ipc("shiftlog", "sync")
    webp = name[:-4] + ".webp"
    rig.wait_for(lambda: _ls(d + "/shots") == [webp] and not os.path.exists(own), 15, what="the picture in the folder")
    _off(rig)
    back = rig.state_path("shiftlog-shots/" + webp)
    rig.wait_for(lambda: os.path.exists(back), 15, what="a copy back here")
    assert _bytes(back) == _bytes(d + "/shots/" + webp)
    assert rig.ipc("shiftlog", "shots", "g1") == back


def check_two_machines_share_their_pictures(rig):
    """Two shells over one folder. A picture put on at one is on the card at
    the other; an order scrapped at one and changed at the other while they
    were apart leaves the picture whole; a scrap keeps it in both archives,
    and taken back it has it still; and one machine's taking a picture off
    never takes a file that the other's archive names."""
    d = os.path.join(rig.home, "two")
    os.makedirs(d)
    grab = _png(os.path.join(rig.home, "two.png"), 200, 120, seed=7)
    a = _machine("alpha", d, {"shiftlog.json": {"log": {}, "scrapped": [], "orders": [_order("t1", "the turbine", AT)]}})
    try:
        b = _machine("beta", d)
        try:
            for m in (a, b):
                m.wait_probe("ShiftLog.orders.map(o => o.id)", ["t1"], 20)
                m.probe(PICTURES + ".grace = 0")
            a.wait_for(lambda: [f for f in _ls(d) if f.endswith(".json")] == ["shiftlog-alpha.json", "shiftlog-beta.json"], 15, what="a file for each machine")
            assert a.ipc("shiftlog", "attach", "t1", grab) == "attaching to: the turbine"
            a.wait_probe("ShiftLog.orders[0].shots.length", 1)
            name = a.probe("ShiftLog.orders[0].shots[0]")
            there = os.path.join(d, "shots", name[:-4] + ".webp")
            b.wait_probe("ShiftLog.orders[0].shots", [name], 15)
            b.ipc("shiftlog", "open")
            b.wait_probe(_shown("t1", name), [True, ""], 15)
            for m in (a, b):
                m.wait_for(lambda m=m: m.ipc("shiftlog", "shots", "t1") == there, 10, what="the one file on both")
            assert _ls(a.state_path("shiftlog-shots")) == [] and _ls(b.state_path("shiftlog-shots")) == []

            # apart: scrapped at one, changed at the other
            for m in (a, b):
                m.write_config({"shiftlog": {"syncFolder": d + "-not"}})
                m.wait_probe("ShiftLog.syncFolder", d + "-not")
            assert a.probe("ShiftLog.removeOrder('t1')") is True
            time.sleep(0.05)
            assert b.ipc("shiftlog", "retitle", "t1", "both turbines") == "retitled: both turbines"
            for m in (a, b):
                m.write_config({"shiftlog": {"syncFolder": d}})
            a.wait_probe("ShiftLog.orders.map(o => [o.title, o.shots])", [["both turbines", [name]]], 20)
            for m in (a, b):
                _run(m)
            assert _kind(there) == "lossless"

            # scrapped: in both archives, and taken back
            assert a.probe("ShiftLog.removeOrder('t1')") is True
            b.wait_probe("ShiftLog.orders.length", 0, 15)
            for m in (a, b):
                m.wait_probe(PICTURES + ".archived", [name], 15)
                m.wait_probe("ShiftLog.steps.loose", [])
                _run(m)
            assert os.path.exists(there), "the scrapped order's picture is gone"
            assert a.probe("(s => s.why)(ShiftLog.steps.go(true))") == ""
            b.wait_probe("ShiftLog.orders.map(o => o.shots)", [[name]], 15)
            b.wait_probe(_shown("t1", name), [True, ""], 15)

            # taken off at one: the archives still name it
            a.probe("ShiftLog.steps.aside(() => { ShiftLog.removeShot('t1', %s); return 1; })" % json.dumps(name))
            a.probe(log.FORGET)
            b.wait_probe("ShiftLog.orders[0].shots", [], 15)
            for m in (a, b):
                _run(m)
            assert os.path.exists(there), "gone though the archives name it"
            for m in (a, b):
                assert _trash(m) == [], _trash(m)
                assert not m.log_errors(), m.log_errors()
        finally:
            b.stop()
    finally:
        a.stop()
