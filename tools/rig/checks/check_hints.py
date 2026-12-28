# tools/rig/checks/check_hints.py
"""The hint of a key that shows only an icon (components/Key.qml's `tip`):
up once the pointer has rested on it, down as it leaves, and nothing made
for a key nobody points at."""

RIG = {"group": "main", "timeout": 60}

KEY = "root.find(root.panel('calc', ''), 'icon', 'show_chart')"
# (the overlay's popups are the window's: the tip is found by its parent)
TIP = "(() => { const k = %s; for (const d of k.children) { if (d.item && String(d.item).includes('SetTip')) return [d.item.opened, d.item.text]; } return null; })()" % KEY


def check_a_key_without_words_says_what_it_does(rig):
    rig.ipc("calc", "open")
    try:
        rig.wait_plate("calc")
        assert rig.probe(TIP) is None, "a tip was made with no pointer near"
        rig.settle(0.6)
        x, y = rig.spot("icon", "show_chart", top="root.panel('calc', '')")
        rig.move(x - 3, y)
        rig.move(x, y)
        rig.wait_probe("(%s ?? [false])[0]" % TIP, True, 6)
        assert rig.probe(TIP)[1] == "The grapher, in its own window"
        rig.move(4, 4)
        rig.wait_probe(TIP, None, 6)
    finally:
        rig.ipc("calc", "close")
