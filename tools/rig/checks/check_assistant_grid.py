# tools/rig/checks/check_assistant_grid.py
"""The assistant's conversation stays on the pixel grid as it scrolls: at
a scale of 1.6 the view coasts by fractions of a device pixel, and the
column of words takes the fraction back, so text drawn natively is set at
whole device pixels wherever the view is (it shimmered against the plate
as it went). What this cannot judge is how smooth it looks."""

RIG = {"size": (1800, 1125), "scale": 1.6, "group": "assistant-grid"}

VIEW = "root.find(null, 'objectName', 'talkView')"
# the column's top in the frame window, in device pixels
TOP = "(function(c) { return c.mapToItem(null, 0, 0).y * 1.6; })(root.find(null, 'objectName', 'talkColumn'))"


def check_scrolled_text_on_the_grid(rig):
    rig.probe("Assistant.chat.clear()")
    rig.probe("(function() { for (let i = 0; i < 30; i++) Assistant.chat.add('claude', 'Paragraph ' + i + ' of words that wrap across the column.\\n\\n```\\ncode ' + i + '\\n```'); })()")
    rig.ipc("assistant", "chat")
    rig.wait_plate("assistant", True)
    try:
        rig.wait_for(lambda: (rig.probe(VIEW + ".contentHeight") or 0) > 3 * (rig.probe(VIEW + ".height") or 1e9) or None, 10,
                     what="the conversation laid out")
        x, y = rig.probe("root.spot(%s)" % VIEW)
        h = rig.probe(VIEW + ".height")
        box = [round((x - 100) * 1.6), round((y - h / 4) * 1.6), 160 * 2, round(h / 2 * 1.6)]
        off = []
        pictures = []
        # 100 is 160 device pixels; the others are fractions of one off it
        rig.probe("%s.stick = false" % VIEW)
        for at in (100.0, 100.1, 100.25, 100.3):
            rig.probe("%s.contentY = %r" % (VIEW, at))
            rig.settle(0.3)
            top = rig.probe(TOP)
            if abs(top - round(top)) > 0.01:
                off.append((at, top))
            pictures.append(rig.image().crop(*box).data)
        assert not off, "the column is off the device pixel grid at (contentY, its top in device pixels) %s" % off
        # each of those rounds to the same device pixel: the same picture
        assert all(p == pictures[0] for p in pictures), "the words moved by part of a device pixel as the view did"
    finally:
        rig.probe("Assistant.chat.clear()")
        rig.ipc("assistant", "close")
        rig.wait_plate("assistant", False)
