# tools/rig/checks/check_assistant_shots.py
"""The pictures a message was sent with, on the assistant's conversation:
a row of thumbnails over the message's words, kept by path alone (no
picture's bytes in assistant.json), a pasted one kept in the cache for it,
one whose file has gone a GONE tile after a restart, and a click on one
holding it up over the pane until Escape puts it down (and nothing else)."""

import json
import os
import struct
import zlib

RIG = {
    "size": (1800, 1125),
    "scale": 1.6,
    "config": {"appearance": {"fontScale": 1.2}},
    "group": "assistant-shots",
    "timeout": 180,
}

PANE = '(Assistant.panes.find(p => p.place === "plate") ?? null)'
# the thumbnails of the conversation on the plate: [image status, gone] each
TILES = """(function(p) {
    const out = [];
    const walk = it => {
        if (it.objectName === 'shotTile' && it.visible)
            out.push([it.status, it.gone]);
        for (const c of it.children ?? []) walk(c);
    };
    walk(root.find(p, 'objectName', 'talkColumn'));
    return out;
})(%s)""" % PANE


def png(path, w, h):
    """A small picture of bands of colour, written without any library."""
    rows = b"".join(b"\0" + b"".join(bytes((x * 255 // w, y * 255 // h, 160)) for x in range(w)) for y in range(h))

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))


def check_sent_pictures_are_shown_and_kept_by_path(rig):
    kept = os.path.join(rig.dir, "kept picture.png")
    doomed = os.path.join(rig.dir, "doomed.png")
    cache = os.path.join(rig.dir, "cache", "criticality", "assistant")
    os.makedirs(cache, exist_ok=True)
    pasted = os.path.join(cache, "clipboard-120000-1.png")
    png(kept, 480, 300)
    png(doomed, 200, 200)
    png(pasted, 300, 420)
    rig.probe("Assistant.chat.clear()")
    rig.ipc("assistant", "chat")
    rig.wait_probe(PANE + "?.tab ?? ''", "chat", 10)
    try:
        rig.probe("Assistant.chat.attach(%s)" % json.dumps(kept))
        rig.probe("Assistant.chat.attach(%s, true)" % json.dumps(pasted))
        rig.probe("Assistant.chat.attach(%s)" % json.dumps(doomed))
        rig.wait_probe("Assistant.chat.attachments.length", 3, 10)
        assert rig.probe("Assistant.chat.send('what are these')") is True
        rig.wait_for(lambda: not rig.probe("Assistant.chat.busy"), 30, what="the reply")
        # three thumbnails over the words, read from their files
        rig.wait_for(lambda: rig.probe(TILES) == [[1, False]] * 3, 10, what="three thumbnails shown (%r)" % rig.probe(TILES))
        assert os.path.exists(pasted), "the pasted picture was removed at send: it could not be shown"
        rig.settle(0.5)
        rig.shot("shots-row")
        # the state file names them by path, and holds none of their bytes
        rig.probe("Assistant.save()")
        state = rig.wait_for(lambda: rig.read_state("assistant.json"), 5, what="assistant.json")
        rows = [r for r in state["chat"]["log"] if r["role"] == "you"]
        assert [p["path"] for p in json.loads(rows[-1]["pics"])] == [kept, pasted, doomed], rows[-1]
        text = json.dumps(state)
        assert "iVBORw0KGgo" not in text, "a picture's bytes went into assistant.json"

        # a click holds it up; Escape puts it down and the plate stays
        at = rig.wait_for(lambda: rig.spot("objectName", "shotTile", top=PANE), 5, what="a thumbnail")
        rig.click(round(at[0]), round(at[1]))
        rig.wait_probe(PANE + ".lightbox?.path ?? ''", kept, 5)
        rig.wait_probe("root.find(%s, 'objectName', 'lightboxImage').status" % PANE, 1, 10)
        # held up at its own size at most: never blown up past its pixels
        # (480 x 300, smaller than the room in the pane)
        size = rig.probe("(function(i) { return [i.implicitWidth, i.implicitHeight]; })(root.find(%s, 'objectName', 'lightboxImage'))" % PANE)
        assert size == [480, 300], size
        rig.settle(0.4)
        rig.shot("shots-lightbox")
        rig.key("Escape")
        rig.wait_probe(PANE + ".lightbox === null", True, 5)
        assert rig.probe(PANE + "?.shown") is True, "Escape on the picture put the plate away"

        # after a restart, a picture whose file has gone is a GONE tile
        os.remove(doomed)
        rig.restart_shell("TERM")
        rig.ipc("assistant", "chat")
        rig.wait_probe(PANE + "?.tab ?? ''", "chat", 15)
        rig.wait_for(lambda: rig.probe(TILES) == [[1, False], [1, False], [3, True]], 15, what="two thumbnails and a GONE tile (%r)" % rig.probe(TILES))
        rig.settle(0.5)
        rig.shot("shots-gone")
    finally:
        rig.probe("(function(p) { if (p && 'lightbox' in p) p.lightbox = null; })(%s)" % PANE)
        rig.probe("Assistant.chat.clear()")
        rig.ipc("assistant", "close")


def check_only_a_picture_of_ours_is_removed_after_use(rig):
    """What the clipboard holds is anyone's to choose. A copied file whose
    name has a line end in it (%0A) said a second line through the attach
    script, "I <path>", which is how a picture the shell saved itself is
    told: a file to remove once used. The script drops such a name, and
    whatever is said, only a file right in the cache folder under the
    script's own name is ever treated as temporary."""
    import subprocess
    from rig import REPO

    fake = os.path.join(rig.dir, "fakebin")
    os.makedirs(fake, exist_ok=True)
    with open(os.path.join(fake, "wl-paste"), "w") as f:
        f.write("#!/bin/sh\ncase \"$*\" in\n  -l) echo text/uri-list;;\n"
                "  *) printf 'file:///tmp/a%%0AI%%20/home/x/victim\\r\\nfile:///tmp/plain%%20name.txt\\r\\n';;\nesac\n")
    os.chmod(os.path.join(fake, "wl-paste"), 0o755)
    said = subprocess.run(["sh", os.path.join(REPO, "services", "assistant-attach.sh"), "clip", os.path.join(rig.dir, "unused")],
                          env=dict(os.environ, PATH=fake + ":" + os.environ["PATH"]), capture_output=True, text=True, timeout=20).stdout
    assert said.splitlines() == ["F /tmp/plain name.txt"], said

    cache = os.path.join(rig.dir, "cache", "criticality", "assistant")
    os.makedirs(os.path.join(cache, "deeper"), exist_ok=True)
    victim = os.path.join(rig.dir, "thesis.png")
    nested = os.path.join(cache, "deeper", "clipboard-120000-2.png")
    named = os.path.join(cache, "notes.png")
    pasted = os.path.join(cache, "clipboard-120000-3.png")
    for p in (victim, nested, named, pasted):
        png(p, 40, 40)
    rig.probe("Assistant.chat.clear()")
    for p in (victim, nested, named, pasted):
        rig.probe("Assistant.chat.attach(%s, true)" % json.dumps(p))
    rig.wait_probe("Assistant.chat.attachments.length", 4, 10)
    assert rig.probe("Assistant.chat.attachments.map(a => a.temp)") == [False, False, False, True]
    for _ in range(4):
        rig.probe("Assistant.chat.detach(0)")
    rig.wait_for(lambda: not os.path.exists(pasted), 5, what="the pasted picture removed")
    rig.settle(0.5)
    for p in (victim, nested, named):
        assert os.path.exists(p), "removed a file that is not a pasted picture of ours: " + p
