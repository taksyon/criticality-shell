# tools/rig/checks/check_reply_tip.py
"""The reply read from its flag (modules/bay/ReplyTip.qml): with a reply of
the assistant's not yet read, the pointer resting on the service bay's
orange flag (the stripe on its outer edge cyan) brings up the reply itself
beside it (which tab, then its words), and neither that nor the pointer
going again makes the reply read
or takes the flag in; a long reply is cut, with a mark that there is more;
the tip is on the screen and clear of its flag along a bar on each of the
four sides, at a large text size; and nothing of it is there while it is
down."""

RIG = {"group": "reply-tip", "timeout": 240, "config": {"bar": {"side": "top"}, "appearance": {"fontScale": 1.35}, "border": {"tools": "bay"}}}

BAY = ("(function walk(i) { if (!i) return null; if (i.edge !== undefined && i.bodyTop !== undefined && i.fingered !== undefined) return i;"
       " for (const k of (i.children || [])) { const f = walk(k); if (f) return f; } return null; })(root.frame('').contentItem)")
TIP = BAY + ".replyTip"
# the flag and the tip on the screen: [x, y, width, height] each
FLAG = "(function(f) { const a = f.mapToItem(null, 0, 0), b = f.mapToItem(null, f.width, f.height); return [Math.min(a.x, b.x), a.y, Math.abs(b.x - a.x), b.y - a.y]; })(%s.flagbox)" % BAY
BOX = "(function(b) { const a = b.mapToItem(null, 0, 0); return [a.x, a.y, b.width, b.height]; })(%s.background)" % TIP
# what the tip's words are, once it is up
WORDS = """(function(t) { const got = {}; (function w(i) { if (!i) return;
    if (i.objectName && i.objectName.startsWith('replyTip')) got[i.objectName] = [i.text, i.visible, i.lineCount];
    for (const k of (i.children || [])) w(k); })(t.contentItem); return got; })(%s)""" % TIP

LONG = "\\n\\n".join("Paragraph %d of a long reply, with **words** enough in it to run past the end of one line of the tip." % n for n in range(1, 40))


def _unread(rig, said="a question"):
    """A reply on the chat tab with nobody looking, and its flag out."""
    rig.move(*[n // 2 for n in rig.size])
    assert rig.probe("Assistant.chat.send('%s')" % said) is True
    rig.wait_probe("Assistant.chat.unseen", True, 20)
    rig.wait_probe("!Assistant.chat.busy", True, 20)
    rig.wait_probe(BAY + ".flagAt >= 0", True, 5)


def _onto_the_flag(rig):
    x, y, w, h = rig.at_rest(lambda: rig.probe(FLAG), what="the flag out")
    assert w > 0 and h > 0, "no flag out: %r" % ([x, y, w, h],)
    rig.move(int(x + w / 2), int(y + h / 2))
    rig.wait_probe(TIP + ".visible", True, 5)
    return [x, y, w, h]


def _off(rig):
    rig.move(*[n // 2 for n in rig.size])
    rig.wait_probe(TIP + ".visible", False, 5)


def _read(rig):
    rig.ipc("assistant", "open")
    rig.wait_probe("Assistant.chat.unseen", False, 10)
    rig.ipc("assistant", "close")
    rig.wait_probe("Assistant.plateOut", None, 5)
    rig.probe("(function() { Assistant.chat.clear(); Assistant.save(); })()")


def check_reply_read_from_its_flag(rig):
    """The reply is read beside the flag, and stays new."""
    mark = rig.mark()
    assert rig.probe("[%s.visible, %s.said, %s.contentItem.item === null]" % (TIP, TIP, TIP)) == [False, None, True], "something of the tip before it was asked for"
    _unread(rig)
    try:
        body = rig.probe("Assistant.chat.log.get(Assistant.chat.replyRow()).body")
        assert rig.probe(TIP + ".contentItem.item === null") is True, "the tip was made before the pointer came"
        _onto_the_flag(rig)
        said = rig.probe(TIP + ".said")
        assert said["tab"] == rig.probe("Assistant.chat.name") and said["more"] is False and said["failed"] is False, said
        assert said["text"] == rig.probe("%s.plain(%s)" % (TIP, "Assistant.chat.log.get(Assistant.chat.replyRow()).body")), (said, body)
        assert "a question" in said["text"], "not the reply: %r" % (said,)
        words = rig.probe(WORDS)
        assert words["replyTipTab"][0] == said["tab"] and words["replyTipWords"][0] == said["text"], words
        assert words["replyTipMore"][1] is False, "a short reply marked as cut: %r" % (words,)
        rig.shot("reply-tip")
        # the flag: its symbol in the assistant's orange, the stripe on
        # its outer edge cyan
        plate = "root.find(%s, 'objectName', 'bayFlagPlate')" % BAY
        assert rig.probe("%s !== null && Qt.colorEqual(%s.accent, Colours.cyan)" % (plate, plate)) is True, "the stripe on the flag of a reply to read is not cyan: %r" % rig.probe("String(%s.accent)" % plate)
        assert rig.probe("Qt.colorEqual(%s.tint('new'), Colours.peach) && Qt.colorEqual(%s.stripe('wait'), Colours.hazard) && Qt.colorEqual(%s.stripe('alarm'), Colours.accent)" % (BAY, BAY, BAY)) is True, "the other colours of the flags changed"
        # read here, it is as new as it was
        rig.settle(1.5)
        assert rig.probe("[Assistant.chat.unseen, Assistant.wanted, %s.flagAt >= 0, %s.visible]" % (BAY, TIP)) == [True, "chat", True, True]
        _off(rig)
        rig.settle(0.5)
        assert rig.probe("[Assistant.chat.unseen, %s.flagAt >= 0]" % BAY) == [True, True], "reading the tip made the reply read"
        # and nothing of it is left
        assert rig.probe("[%s.said, %s.contentItem.item === null]" % (TIP, TIP)) == [None, True]
        assert not rig.log_errors(since=mark), rig.log_errors(since=mark)
    finally:
        _read(rig)
    rig.wait_probe(BAY + ".flagAt", -1, 5)


def check_long_reply_is_cut(rig):
    """A long reply stops at a limit, and says there is more."""
    _unread(rig)
    try:
        rig.probe("Assistant.chat.add('claude', \"%s\")" % LONG)
        _onto_the_flag(rig)
        said = rig.probe(TIP + ".said")
        most, lines = rig.probe("[%s.most, %s.lines]" % (TIP, TIP))
        assert said["more"] is True and len(said["text"]) <= most and said["text"].startswith("Paragraph 1 of a long reply, with words enough"), said
        words = rig.probe(WORDS)
        assert words["replyTipMore"][1] is True and "More" in words["replyTipMore"][0], words
        assert 4 <= words["replyTipWords"][2] <= lines, "lines of the tip: %r of %r" % (words["replyTipWords"][2], lines)
        assert rig.probe(TIP + ".cut") is True
        x, y, w, h = rig.probe(BOX)
        assert y >= 0 and y + h <= rig.size[1], "the tip runs off the screen: %r of %r" % ([x, y, w, h], rig.size)
        rig.shot("reply-tip-long")
        _off(rig)
    finally:
        _read(rig)


def check_tip_on_the_screen_on_every_side(rig):
    """Beside its flag and whole on the screen, wherever the bar is."""
    W, H = rig.size
    try:
        for side in ("left", "right", "bottom", "top"):
            rig.write_config({"bar": {"side": side}})
            rig.wait_probe("Config.bar.side", side, 5)
            _unread(rig, "a question with the bar on the " + side)
            try:
                rig.probe("Assistant.chat.add('claude', \"%s\")" % LONG)
                fx, fy, fw, fh = _onto_the_flag(rig)
                x, y, w, h = rig.probe(BOX)
                assert w > 100 and h > 40, "no tip to speak of: %r" % ([x, y, w, h],)
                assert x >= 0 and y >= 0 and x + w <= W and y + h <= H, "bar %s: the tip is off the screen: %r of %r" % (side, [x, y, w, h], [W, H])
                assert x + w <= fx or x >= fx + fw, "bar %s: the tip %r lies over its flag %r" % (side, [x, y, w, h], [fx, fy, fw, fh])
                # on the screen's side of the flag, and near it
                inside = x + w <= fx if fx > W / 2 else x >= fx + fw
                assert inside, "bar %s: the tip %r is on the frame's side of its flag %r" % (side, [x, y, w, h], [fx, fy, fw, fh])
                assert min(abs(fx - (x + w)), abs(x - (fx + fw))) < 40, "bar %s: the tip %r is far from its flag %r" % (side, [x, y, w, h], [fx, fy, fw, fh])
                assert rig.probe("Assistant.chat.unseen") is True
                rig.shot("reply-tip-bar-" + side)
                _off(rig)
            finally:
                _read(rig)
    finally:
        rig.write_config({"bar": {"side": "top"}})
        rig.wait_probe("Config.bar.side", "top", 5)
