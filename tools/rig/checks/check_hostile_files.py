# tools/rig/checks/check_hostile_files.py
"""Paths and words another program chose, held to what they should be: the
Markdown reader and a notification's picture given a pipe, a device or a
file of many megabytes (none is opened: a pipe holds whoever opens it and
/dev/zero never ends), a player's cover art the same, the shift log's IPC
given words too long to keep, a clipboard entry whose id is no number, a
weather lookup answered with something that is no place, and a picture on
the clipboard longer than a message may carry."""

import os
import subprocess

from rig import REPO, static, tool

RIG = {"group": "hostile-files", "files": {"home/notes/plain.md": "# Plain\n\nwords\n"}}

SCRIPT = os.path.join(REPO, "services", "assistant-attach.sh")


def _png(path, w=8, h=8):
    import struct
    import zlib

    rows = b"".join(b"\x00" + b"\x40\x80\xc0" * w for _ in range(h))

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))


def _alive(rig):
    """The shell's own thread answers: a read of a pipe on it never would."""
    assert rig.probe("1 + 1") == 2


def check_reader_opens_only_a_file_of_a_page_s_size(rig):
    mark = rig.mark()
    notes = os.path.join(rig.home, "notes")
    pipe = os.path.join(notes, "pipe.md")
    zero = os.path.join(notes, "zero.md")
    big = os.path.join(notes, "big.md")
    grows = os.path.join(notes, "grows.md")
    os.mkfifo(pipe)
    os.symlink("/dev/zero", zero)
    with open(big, "wb") as f:
        f.truncate(5 * 1024 * 1024)
    with open(grows, "w") as f:
        f.write("# Small\n")
    try:
        for path, why in ((pipe, "not a file to read"), (zero, "not a file to read"), (notes, "not a file to read"),
                          (big, "too large to read here (5 MiB, 4 at most)")):
            rig.ipc("reader", "file", path)
            rig.wait_probe("Reader.path", path)
            rig.wait_probe("Reader.read", True)
            _alive(rig)
            assert rig.probe("Reader.fault") == why, (path, rig.probe("Reader.fault"))
            assert rig.probe("Reader.source") == "" and rig.probe("Reader.text") == ""
        # a plain file still reads, and one that is not there is still a new one
        plain = os.path.join(notes, "plain.md")
        rig.ipc("reader", "file", plain)
        rig.wait_probe("Reader.text", "# Plain\n\nwords\n")
        assert rig.probe("Reader.fault") == ""
        rig.ipc("reader", "file", os.path.join(notes, "new.md"))
        rig.wait_probe("Reader.missing", True)
        assert rig.probe("Reader.fault") == ""
        # a file that grows past the most while it is open is let go of
        rig.ipc("reader", "file", grows)
        rig.wait_probe("Reader.text", "# Small\n")
        with open(grows, "ab") as f:
            f.truncate(6 * 1024 * 1024)
        rig.wait_probe("Reader.fault", "too large to read here (6 MiB, 4 at most)", 10)
        assert rig.probe("Reader.source") == ""
        _alive(rig)
    finally:
        rig.ipc("reader", "file", os.path.join(notes, "plain.md"))
        rig.ipc("reader", "close")
    assert not rig.log_errors(since=mark)


def check_a_picture_another_program_names_is_a_regular_file(rig):
    mark = rig.mark()
    pipe = os.path.join(rig.dir, "art.png")
    real = os.path.join(rig.dir, "real.png")
    os.mkfifo(pipe)
    _png(real)
    js = lambda s: '"%s"' % s
    assert rig.probe("Notifs.iconSource(%s)" % js(pipe)) == ""
    assert rig.probe("Notifs.iconSource(%s)" % js("file://" + pipe)) == ""
    assert rig.probe("Notifs.iconSource(%s)" % js("/dev/zero")) == ""
    assert rig.probe("Notifs.iconSource(%s)" % js("https://example.invalid/a.png")) == ""
    assert rig.probe("Notifs.iconSource(%s)" % js(real)) == "file://" + real
    assert rig.probe("Players.artSource(%s)" % js(pipe)) == ""
    assert rig.probe("Players.artSource(%s)" % js("file://" + pipe)) == ""
    assert rig.probe("Players.artSource(%s)" % js(real)) == "file://" + real
    # sent for real: the card comes up and the shell goes on answering
    bus = rig.env()["DBUS_SESSION_BUS_ADDRESS"]
    for icon, image in ((pipe, pipe), (real, real)):
        r = subprocess.run(
            [tool("dbus-send"), "--bus=" + bus, "--print-reply=literal", "--dest=org.freedesktop.Notifications",
             "/org/freedesktop/Notifications", "org.freedesktop.Notifications.Notify",
             "string:rig", "uint32:0", "string:" + icon, "string:a picture", "string:from a path of the sender's", "array:string:",
             "dict:string:variant:image-path,string:" + image, "int32:4000"],
            env=rig.env(), stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=20)
        assert r.returncode == 0, r.stderr
        rig.settle(1.0)
        _alive(rig)
    assert not rig.log_errors(since=mark)


def check_shiftlog_ipc_keeps_no_words_past_a_length(rig):
    rig.wait_probe("ShiftLog.loaded", True, 15)
    long = "x" * 12001
    before = rig.probe("[ShiftLog.orders.length, JSON.stringify(ShiftLog.log).length]")
    assert rig.ipc("shiftlog", "add", long).strip() == "too long: 12001 characters, 12000 at most"
    assert rig.ipc("shiftlog", "wo", long).strip().startswith("too long")
    assert rig.ipc("shiftlog", "wo", "fit the new seal").strip() == "work order hung"
    assert rig.ipc("shiftlog", "summary", "fit the new seal", long).strip().startswith("too long")
    assert rig.ipc("shiftlog", "done", "fit the new seal", long).strip().startswith("too long")
    order = rig.probe("ShiftLog.orders.find(o => o.title === 'fit the new seal')")
    assert order["open"] is True and not order.get("summary"), order
    assert rig.probe("[ShiftLog.orders.length, JSON.stringify(ShiftLog.log).length]") == [before[0] + 1, before[1]]
    assert rig.ipc("shiftlog", "done", "fit the new seal", "seal fitted").strip().startswith("tag cleared")


def check_small_things_from_outside_are_held(rig):
    # a clipboard entry is named by a number, which names a file in the cache
    got = rig.probe("Clipboard.parse('../../x\\t[[ binary data 1 KiB png 1x1 ]]\\n12\\thello\\n7\\t[[ binary data 2 KiB png 4x4 ]]').map(e => e.id)")
    assert got == ["12", "7"], got
    # a weather lookup answered with what is no place asks for no forecast
    gen = rig.probe("Weather.generation")
    for la, lo in (("'12&hourly=x'", "5"), ("91", "5"), ("12", "'x'"), ("null", "null")):
        rig.probe("Weather.error = ''")
        rig.probe("Weather.fix(%d, %s, %s, 'Nowhere')" % (gen, la, lo))
        assert rig.probe("Weather.error") == "NO FIX ON LOCATION", (la, lo)
    rig.probe("Weather.fix(%d, 12.5, -5.25, '%s')" % (gen, "n" * 500))
    assert rig.probe("[Weather.lat, Weather.lon, Weather.place.length]") == [12.5, -5.25, 80]


@static
def check_a_pasted_picture_is_held_to_what_a_message_carries():
    """No rig: the attach script with a stand-in wl-paste that offers a
    picture of five megabytes, and one of a few bytes."""
    import tempfile

    with tempfile.TemporaryDirectory() as d:
        fake = os.path.join(d, "bin")
        os.makedirs(fake)
        for size, want in ((5000000, "E the picture on the clipboard is over 4.5 MB"), (100, None)):
            with open(os.path.join(fake, "wl-paste"), "w") as f:
                f.write("#!/bin/sh\ncase \"$*\" in\n  -l) echo image/png;;\n  *) head -c %d /dev/zero;;\nesac\n" % size)
            os.chmod(os.path.join(fake, "wl-paste"), 0o755)
            cache = os.path.join(d, "cache%d" % size)
            said = subprocess.run(["sh", SCRIPT, "clip", cache], env=dict(os.environ, PATH=fake + ":" + os.environ["PATH"]),
                                  capture_output=True, text=True, timeout=30).stdout.strip()
            if want:
                assert said == want, said
                assert os.listdir(cache) == [], os.listdir(cache)
            else:
                assert said.startswith("I " + cache + "/clipboard-"), said
                assert os.path.getsize(said[2:]) == 100
